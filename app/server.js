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

    await dbPool.query(`
      CREATE TABLE IF NOT EXISTS dishes (
        id INT AUTO_INCREMENT PRIMARY KEY,
        name VARCHAR(100) NOT NULL,
        restaurant VARCHAR(100) NOT NULL,
        city VARCHAR(50) NOT NULL,
        price DECIMAL(10,2) NOT NULL,
        media_key VARCHAR(255) NOT NULL,
        media_type VARCHAR(20) NOT NULL,
        is_available BOOLEAN DEFAULT TRUE,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      )
    `);

    await dbPool.query(`
      CREATE TABLE IF NOT EXISTS orders (
        id INT AUTO_INCREMENT PRIMARY KEY,
        order_code VARCHAR(30) DEFAULT 'ORD-1001',
        dish_name TEXT NOT NULL,
        customer_name VARCHAR(100) NOT NULL,
        address TEXT,
        city VARCHAR(50) NOT NULL,
        payment_method VARCHAR(50) DEFAULT 'UPI',
        amount DECIMAL(10,2) NOT NULL,
        status VARCHAR(80) DEFAULT 'Order Placed',
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      )
    `);

    // जुने टेबल्स असल्यास नवीन कॉलम्स सुरक्षितपणे जोडणे
    const alterQueries = [
      "ALTER TABLE dishes ADD COLUMN is_available BOOLEAN DEFAULT TRUE",
      "ALTER TABLE orders ADD COLUMN order_code VARCHAR(30) DEFAULT 'ORD-1001'",
      "ALTER TABLE orders ADD COLUMN address TEXT",
      "ALTER TABLE orders ADD COLUMN payment_method VARCHAR(50) DEFAULT 'UPI'",
      "ALTER TABLE orders MODIFY COLUMN dish_name TEXT NOT NULL",
      "ALTER TABLE orders MODIFY COLUMN status VARCHAR(80) DEFAULT 'Order Placed'"
    ];
    for (const q of alterQueries) {
      try { await dbPool.query(q); } catch (e) { /* कॉलम आधीच असल्यास दुर्लक्ष करा */ }
    }

    console.log('Connected to RDS MySQL & Production Tables Verified!');
  } catch (err) {
    console.error('Database Init Error:', err.message);
  }
}

app.get('/health', (req, res) => {
  res.status(200).json({ status: 'UP', service: 'Foodi Ind Production API' });
});

// सर्व डिशेस आणि S3 Pre-Signed URLs आणणे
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

// नवीन डिश आणि फोटो/व्हिडिओ S3 + RDS मध्ये अपलोड करणे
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
      'INSERT INTO dishes (name, restaurant, city, price, media_key, media_type, is_available) VALUES (?, ?, ?, ?, ?, ?, TRUE)',
      [name, restaurant, city, price, mediaKey, mediaType]
    );

    res.status(201).json({ message: 'Dish & Media uploaded to S3 & RDS successfully!' });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// Super User: डिश Available / Not Available टॉगल करणे
app.put('/api/dishes/:id/availability', async (req, res) => {
  try {
    const { is_available } = req.body;
    await dbPool.query('UPDATE dishes SET is_available = ? WHERE id = ?', [is_available ? 1 : 0, req.params.id]);
    res.json({ message: 'Dish availability updated!' });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// Customer: Multiple Items + Payment Method सह नवीन ऑर्डर टाकणे
app.post('/api/orders', async (req, res) => {
  try {
    const { items_summary, customer_name, address, city, payment_method, amount } = req.body;
    const orderCode = 'ORD-' + Math.floor(100000 + Math.random() * 900000);
    await dbPool.query(
      'INSERT INTO orders (order_code, dish_name, customer_name, address, city, payment_method, amount, status) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [orderCode, items_summary, customer_name, address || 'Pune, MH', city || 'Pune', payment_method || 'UPI', amount, 'Order Placed (Paid)']
    );
    res.status(201).json({ message: 'Order Placed Successfully!', order_code: orderCode });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// सर्व ऑर्डर्स आणणे
app.get('/api/orders', async (req, res) => {
  try {
    if (!dbPool) return res.json([]);
    const [rows] = await dbPool.query('SELECT * FROM orders ORDER BY id DESC');
    res.json(rows);
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// Super User: ऑर्डर स्टेटस अपडेट करणे (Accept / Out for Delivery / Delivered / Not Available)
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