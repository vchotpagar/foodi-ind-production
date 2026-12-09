output "vpc_id" {
  description = "Foodi Ind Production VPC ID"
  value       = aws_vpc.foodi_vpc.id
}

output "eks_cluster_name" {
  description = "Amazon EKS Cluster Name"
  value       = aws_eks_cluster.foodi_eks.name
}

output "rds_mysql_endpoint" {
  description = "Private RDS MySQL Endpoint"
  value       = aws_db_instance.foodi_mysql.endpoint
}

output "s3_media_bucket" {
  description = "S3 Bucket for Food Photos and Videos"
  value       = aws_s3_bucket.food_media_bucket.id
}

output "db_secret_name" {
  description = "AWS Secrets Manager Name for MySQL Credentials"
  value       = aws_secretsmanager_secret.db_secret.name
}

output "wfh_bastion_instance_id" {
  description = "WFH Developer Bastion Instance ID (Connect via SSM)"
  value       = aws_instance.wfh_bastion.id
}