# 1. Application Load Balancer (ALB) Security Group - Public Traffic साठी
resource "aws_security_group" "alb_sg" {
  name        = "foodi-ind-alb-sg"
  description = "Allow HTTP and HTTPS from Internet"
  vpc_id      = aws_vpc.foodi_vpc.id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "foodi-alb-sg"
  }
}

# 2. Work-From-Home (WFH) Developer & Admin Bastion Security Group
# टीप: यात आपण पोर्ट 22 (SSH) उघडा न ठेवता AWS SSM Session Manager वापरणार आहोत (Zero-Trust Security)
resource "aws_security_group" "wfh_bastion_sg" {
  name        = "foodi-ind-wfh-bastion-sg"
  description = "Security group for WFH developers connecting via AWS SSM"
  vpc_id      = aws_vpc.foodi_vpc.id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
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
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "foodi-eks-app-sg"
  }
}

# 4. RDS MySQL Database Security Group (Private DB Layer)
resource "aws_security_group" "rds_db_sg" {
  name        = "foodi-ind-rds-db-sg"
  description = "Allow MySQL port 3306 only from EKS Apps and WFH Bastion"
  vpc_id      = aws_vpc.foodi_vpc.id

  ingress {
    description     = "MySQL access from EKS Containers"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.eks_app_sg.id]
  }

  ingress {
    description     = "DB Debugging from WFH Bastion"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.wfh_bastion_sg.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "foodi-rds-db-sg"
  }
}