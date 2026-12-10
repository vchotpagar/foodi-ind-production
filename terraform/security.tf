# 1. Application Load Balancer (ALB) Security Group
resource "aws_security_group" "alb_sg" {
  name        = "foodi-ind-alb-sg"
  description = "Allow HTTP and HTTPS from Internet"
  vpc_id      = aws_vpc.foodi_vpc.id

  ingress {
    description = "HTTP from Internet"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS from Internet"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Forward traffic only inside VPC"
    from_port   = 0
    to_port     = 65535
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/16"]
  }

  tags = {
    Name = "foodi-alb-sg"
  }
}

# 2. Work-From-Home (WFH) Developer Bastion Security Group
resource "aws_security_group" "wfh_bastion_sg" {
  name        = "foodi-ind-wfh-bastion-sg"
  description = "Security group for WFH developers connecting via AWS SSM"
  vpc_id      = aws_vpc.foodi_vpc.id

  egress {
    description = "Allow HTTPS outbound for SSM and package updates"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Allow internal VPC traffic"
    from_port   = 0
    to_port     = 65535
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/16"]
  }

  tags = {
    Name = "foodi-wfh-bastion-sg"
  }
}

# 3. EKS Application Security Group (Private App Layer)
resource "aws_security_group" "eks_app_sg" {
  name        = "foodi-ind-eks-app-sg"
  description = "Allow traffic only from ALB and WFH Bastion"
  vpc_id      = aws_vpc.foodi_vpc.id

  ingress {
    description     = "Traffic from Load Balancer"
    from_port       = 0
    to_port         = 65535
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_sg.id]
  }

  ingress {
    description     = "Admin access from WFH Bastion"
    from_port       = 0
    to_port         = 65535
    protocol        = "tcp"
    security_groups = [aws_security_group.wfh_bastion_sg.id]
  }

  egress {
    description = "Allow HTTPS outbound to AWS APIs (ECR, S3, Secrets Manager)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Allow internal VPC communication (RDS & EKS Nodes)"
    from_port   = 0
    to_port     = 65535
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/16"]
  }

  tags = {
    Name = "foodi-eks-app-sg"
  }
}

# 4. RDS MySQL Database Security Group (Fully Isolated - No Outbound Egress)
resource "aws_security_group" "rds_db_sg" {
  name        = "foodi-ind-rds-db-sg"
  description = "Allow MySQL port 3306 only from EKS Apps and WFH Bastion"
  vpc_id      = aws_vpc.foodi_vpc.id

  ingress {
    description     = "MySQL access from EKS Containers"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.eks_app_sg.id,
      aws_eks_cluster.foodi_eks.vpc_config[0].cluster_security_group_id]
  }

  ingress {
    description     = "DB Debugging from WFH Bastion"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.wfh_bastion_sg.id]
  }

  tags = {
    Name = "foodi-rds-db-sg"
  }
}