# 1. Amazon EKS Cluster साठी IAM Role
resource "aws_iam_role" "eks_cluster_role" {
  name = "foodi-ind-eks-cluster-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "eks.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "eks_cluster_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
  role       = aws_iam_role.eks_cluster_role.name
}

# EKS Secrets ----KMS Key (AWS-0039 Fix)
resource "aws_kms_key" "eks_kms" {
  description             = "KMS key for Foodi Ind EKS Secretes"
  deletion_window_in_days = 7
  enable_key_rotation     = true
}

# 2. Amazon EKS Cluster (Private App Subnets मध्ये सुरक्षित)
resource "aws_eks_cluster" "foodi_eks" {
  name     = "foodi-ind-cluster"
  role_arn = aws_iam_role.eks_cluster_role.arn
  version  = "1.37"

  vpc_config {
    subnet_ids              = [aws_subnet.private_app_subnet_1.id, aws_subnet.private_app_subnet_2.id]
    security_group_ids      = [aws_security_group.eks_app_sg.id]
    endpoint_private_access = true
    endpoint_public_access  = true # लॅपटॉपवरून kubectl चालवण्यासाठी सध्या true ठेवले आहे
  }

  encryption_config {
    provider {
      key_arn = aws_kms_key.eks_kms.arn
    }
    resources = ["secrets"]
  }

  depends_on = [aws_iam_role_policy_attachment.eks_cluster_policy]

  tags = {
    Name    = "foodi-ind-eks-cluster"
    Project = "Foodi-Ind"
  }
}

# 3. EKS Worker Nodes साठी IAM Role आणि Permissions
resource "aws_iam_role" "eks_node_role" {
  name = "foodi-ind-eks-node-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })
}

# EKS Worker Node ला लागणाऱ्या मूलभूत पॉलिसीज
resource "aws_iam_role_policy_attachment" "node_worker_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
  role       = aws_iam_role.eks_node_role.name
}

resource "aws_iam_role_policy_attachment" "node_cni_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
  role       = aws_iam_role.eks_node_role.name
}

resource "aws_iam_role_policy_attachment" "node_ecr_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
  role       = aws_iam_role.eks_node_role.name
}

# Foodi Ind App ला S3 आणि Secrets Manager वापरण्यासाठी अधिकार
resource "aws_iam_role_policy_attachment" "node_s3_policy" {
  policy_arn = "arn:aws:iam::aws:policy/AmazonS3FullAccess"
  role       = aws_iam_role.eks_node_role.name
}

resource "aws_iam_role_policy_attachment" "node_secrets_policy" {
  policy_arn = "arn:aws:iam::aws:policy/SecretsManagerReadWrite"
  role       = aws_iam_role.eks_node_role.name
}

# Foodi Ind App ला Encrypted S3 Bucket साठी KMS Key वापरण्याची परवानगी
resource "aws_iam_role_policy" "node_kms_s3_policy" {
  name = "foodi-ind-node-kms-s3-policy"
  role = aws_iam_role.eks_node_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "kms:GenerateDataKey",
          "kms:Decrypt",
          "kms:DescribeKey"
        ]
        Resource = "*"
      }
    ]
  })
}

# 4. Launch Template (Pod ला Node चा IAM Role वापरता यावा म्हणून IMDSv2 Hop Limit = 2)
resource "aws_launch_template" "eks_nodes_lt" {
  name_prefix = "foodi-ind-eks-lt-"

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }
}

# 5. EKS Managed Worker Node Group (Private App Subnets मध्ये)
resource "aws_eks_node_group" "foodi_nodes" {
  cluster_name    = aws_eks_cluster.foodi_eks.name
  node_group_name = "foodi-ind-worker-nodes"
  node_role_arn   = aws_iam_role.eks_node_role.arn
  subnet_ids      = [aws_subnet.private_app_subnet_1.id, aws_subnet.private_app_subnet_2.id]
  instance_types  = ["t3.medium"]

  launch_template {
    id      = aws_launch_template.eks_nodes_lt.id
    version = aws_launch_template.eks_nodes_lt.latest_version
  }

  scaling_config {
    desired_size = 2
    max_size     = 4
    min_size     = 1
  }

  depends_on = [
    aws_iam_role_policy_attachment.node_worker_policy,
    aws_iam_role_policy_attachment.node_cni_policy,
    aws_iam_role_policy_attachment.node_ecr_policy,
  ]

  tags = {
    Name    = "foodi-ind-eks-node"
    Project = "Foodi-Ind"
  }
}