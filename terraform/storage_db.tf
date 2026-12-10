# 1. S3 बकेटसाठी युनिक नाव तयार करण्याकरिता Random Suffix
resource "random_id" "bucket_suffix" {
  byte_length = 4
}

# 2. Foodi Ind फूड फोटो आणि व्हिडिओसाठी S3 Bucket
resource "aws_s3_bucket" "food_media_bucket" {
  bucket        = "foodi-ind-media-${random_id.bucket_suffix.hex}"
  force_destroy = true # लॅब संपल्यावर आत फोटो असले तरी बकेट सहज डिलीट होईल

  tags = {
    Name    = "foodi-ind-media-bucket"
    Project = "Foodi-Ind"
  }
}

# S3 बकेटवर सार्वजनिक अपलोड ब्लॉक ठेवणे (फक्त IAM Role द्वारेच अपलोड होईल)
resource "aws_s3_bucket_public_access_block" "media_bucket_access" {
  bucket = aws_s3_bucket.food_media_bucket.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# S3 Bucket एन्क्रिप्शनसाठी स्वतंत्र Customer Managed KMS Key (AWS-0132 Fix)
resource "aws_kms_key" "s3_kms" {
  description             = "KMS key for Foodi Ind S3 Food Media Encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "media_bucket_encryption" {
  bucket = aws_s3_bucket.food_media_bucket.id

  rule {
    apply_server_side_encryption_by_default {
      kms_master_key_id = aws_kms_key.s3_kms.arn
      sse_algorithm     = "aws:kms"
    }
  }
}

# ब्राउझरवरून S3 मधील इमेज/व्हिडिओ दाखवण्यासाठी CORS नियम
resource "aws_s3_bucket_cors_configuration" "media_bucket_cors" {
  bucket = aws_s3_bucket.food_media_bucket.id

  cors_rule {
    allowed_headers = ["*"]
    allowed_methods = ["GET", "PUT", "POST"]
    allowed_origins = ["*"]
    max_age_seconds = 3000
  }
}

# 3. RDS MySQL साठी सुरक्षित पासवर्ड तयार करणे व AWS Secrets Manager मध्ये ठेवणे
resource "random_password" "db_password" {
  length           = 16
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

resource "aws_secretsmanager_secret" "db_secret" {
  name                    = "foodi-ind-mysql-credentials-${random_id.bucket_suffix.hex}"
  recovery_window_in_days = 0 # डिलीट केल्यावर लगेच साफ होण्यासाठी
}

resource "aws_secretsmanager_secret_version" "db_secret_val" {
  secret_id = aws_secretsmanager_secret.db_secret.id
  secret_string = jsonencode({
    username = "admin"
    password = random_password.db_password.result
    dbname   = "foodi_ind_db"
  })
}

# 4. Private DB Subnets चा ग्रुप तयार करणे
resource "aws_db_subnet_group" "foodi_db_subnet_group" {
  name       = "foodi-ind-db-subnet-group"
  subnet_ids = [aws_subnet.private_db_subnet_1.id, aws_subnet.private_db_subnet_2.id]

  tags = {
    Name = "foodi-ind-db-subnet-group"
  }
}

# 5. Private Amazon RDS (MySQL 8.0) Database Instance
resource "aws_db_instance" "foodi_mysql" {
  identifier             = "foodi-ind-mysql-db"
  engine                 = "mysql"
  engine_version         = "8.0"
  instance_class         = "db.t3.micro"
  allocated_storage      = 20
  storage_type           = "gp3"
  storage_encrypted      = true # डेटाबेस स्टोरेज एन्क्रिप्शन सुरू केले (AWS-0080 Fix)
  db_name                = "foodi_ind_db"
  username               = "admin"
  password               = random_password.db_password.result
  db_subnet_group_name   = aws_db_subnet_group.foodi_db_subnet_group.name
  vpc_security_group_ids = [aws_security_group.rds_db_sg.id]
  publicly_accessible    = false # बाहेरच्या इंटरनेटवरून पूर्णपणे बंद
  skip_final_snapshot    = true

  tags = {
    Name    = "foodi-ind-mysql-rds"
    Project = "Foodi-Ind"
  }
}