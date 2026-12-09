const express = require('express');
const multer = require('multer');
const mysql = require('mysql2/promise');
const { S3Client, PutObjectCommand, GetObjectCommand } = require('@aws-sdk/client-s3');
const { getSignedUrl } = require('@aws-sdk/s3-request-presigner');
const { SecretsManagerClient, GetSecretValueCommand } = require('@aws-sdk/client-secrets-manager');
const path = require('path');

const app = express();
const upload = multer({ storage: multer.memoryStorage() });
const REGION = process.env.AWS_REGION || 'ap-south-1';

const s3Client = new S3Client({ region: REGION });
const secretsClient = new SecretsManagerClient({ region: REGION });

app.use(express.json());
app.use(express.static(path.join(__dirname, 'public')));

let dbPool;

// 1. AWS Secrets Manager मधून MySQL पासवर्ड घेऊन Database कनेक्ट करणे
async function initDatabase() {
  try {
    let dbUser = process.env.DB_USER || 'admin';
    let dbPass = process.env.DB_PASS || 'localpass';
    let dbName = process.env.DB_NAME || 'foodi_ind_db';

    if (process.env.DB_SECRET_NAME) {
      const secretResp = await secretsClient.send(
        new GetSecretValueCommand({ SecretId: process.env.DB_SECRET_NAME })
      );
      const secret = JSON.parse(secretResp.SecretString);
      dbUser = secret.username;
      dbPass = secret.password;
      dbName = secret.dbname;
    }

    dbPool = mysql.createPool({
      host: process.env.DB_HOST,
      user: dbUser,
      password: dbPass,
      database: dbName,
      waitForConnections: true,
      connectionLimit: 10
    });

    // आवश्यक टेबल्स आपोआप तयार करणे
    await dbPool.query(`
      CREATE TABLE IF NOT EXISTS dishes (
        id INT AUTO_INCREMENT PRIMARY KEY,
        name VARCHAR(100) NOT NULL,
        restaurant VARCHAR(100) NOT NULL,
        city VARCHAR(50) NOT NULL,
        price DECIMAL(10,2) NOT NULL,
        media_key VARCHAR(255) NOT NULL,
        media_type VARCHAR(20) NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      )
    `);

    await dbPool.query(`
      CREATE TABLE IF NOT EXISTS orders (
        id INT AUTO_INCREMENT PRIMARY KEY,
        dish_name VARCHAR(100) NOT NULL,
        customer_name VARCHAR(100) NOT NULL,
        city VARCHAR(50) NOT NULL,
        amount DECIMAL(10,2) NOT NULL,
        status VARCHAR(50) DEFAULT 'Order Placed',
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      )
    `);
    console.log('Connected to RDS MySQL & Tables Verified!');
  } catch (err) {
    console.error('Database Init Error:', err.message);
  }
}

// 2. Kubernetes Readiness/Liveness Probe साठी Health Check
app.get('/health', (req, res) => {
  res.status(200).json({ status: 'UP', service: 'Foodi Ind Production API' });
});

// 3. सर्व डिशेस आणि त्यांचे S3 फोटो/व्हिडिओ URL आणणे
app.get('/api/dishes', async (req, res) => {
  try {
    if (!dbPool) return res.json([]);
    const [rows] = await dbPool.query('SELECT * FROM dishes ORDER BY id DESC');
    const bucket = process.env.S3_BUCKET_NAME;

    for (let dish of rows) {
      if (bucket && dish.media_key) {
        const cmd = new GetObjectCommand({ Bucket: bucket, Key: dish.media_key });
        dish.media_url = await getSignedUrl(s3Client, cmd, { expiresIn: 3600 });
      }
    }
    res.json(rows);
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// 4. Restaurant Partner Role: लॅपटॉपवरून फोटो/व्हिडिओ S3 वर अपलोड करून RDS मध्ये सेव्ह करणे
app.post('/api/dishes', upload.single('media'), async (req, res) => {
  try {
    const { name, restaurant, city, price } = req.body;
    const file = req.file;
    if (!file) return res.status(400).json({ error: 'Please select an image or video file' });

    const bucket = process.env.S3_BUCKET_NAME;
    const mediaKey = `uploads/${Date.now()}-${file.originalname.replace(/\s+/g, '_')}`;
    const mediaType = file.mimetype.startsWith('video') ? 'video' : 'image';

    await s3Client.send(
      new PutObjectCommand({
        Bucket: bucket,
        Key: mediaKey,
        Body: file.buffer,
        ContentType: file.mimetype
      })
    );

    await dbPool.query(
      'INSERT INTO dishes (name, restaurant, city, price, media_key, media_type) VALUES (?, ?, ?, ?, ?, ?)',
      [name, restaurant, city, price, mediaKey, mediaType]
    );

    res.status(201).json({ message: 'Dish & Media uploaded to S3 & RDS successfully!' });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// 5. Customer Role: नवीन ऑर्डर टाकणे
app.post('/api/orders', async (req, res) => {
  try {
    const { dish_name, customer_name, city, amount } = req.body;
    await dbPool.query(
      'INSERT INTO orders (dish_name, customer_name, city, amount) VALUES (?, ?, ?, ?)',
      [dish_name, customer_name, city, amount]
    );
    res.status(201).json({ message: 'Order Placed Successfully!' });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// 6. सर्व ऑर्डर्स पाहणे (Customer, Restaurant, Rider, Admin साठी)
app.get('/api/orders', async (req, res) => {
  try {
    if (!dbPool) return res.json([]);
    const [rows] = await dbPool.query('SELECT * FROM orders ORDER BY id DESC');
    res.json(rows);
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// 7. Restaurant / Rider / Admin Role: ऑर्डरचे स्टेटस बदलणे
app.put('/api/orders/:id/status', async (req, res) => {
  try {
    const { status } = req.body;
    await dbPool.query('UPDATE orders SET status = ? WHERE id = ?', [status, req.params.id]);
    res.json({ message: 'Order Status Updated!' });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

const PORT = process.env.PORT || 3000;
app.listen(PORT, async () => {
  console.log(`Foodi Ind Server running on port ${PORT}`);
  await initDatabase();
});