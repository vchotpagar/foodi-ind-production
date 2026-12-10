# 1. सर्वात नवीन Amazon Linux 2023 AMI ऑटोमॅटिक शोधणे
data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023*-x86_64"]
  }
}

# 2. WFH Bastion सर्व्हरसाठी IAM Role (AWS SSM द्वारे विना-पासवर्ड/विना-Key लॉगिनसाठी)
resource "aws_iam_role" "wfh_bastion_role" {
  name = "foodi-ind-wfh-bastion-role"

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

resource "aws_iam_role_policy_attachment" "ssm_policy" {
  role       = aws_iam_role.wfh_bastion_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "wfh_bastion_profile" {
  name = "foodi-ind-wfh-bastion-profile"
  role = aws_iam_role.wfh_bastion_role.name
}

# 3. WFH Developer Jump Host (EC2 Instance in Public Subnet)
resource "aws_instance" "wfh_bastion" {
  ami                    = data.aws_ami.amazon_linux_2023.id
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.public_subnet_1.id
  vpc_security_group_ids = [aws_security_group.wfh_bastion_sg.id]
  iam_instance_profile   = aws_iam_instance_profile.wfh_bastion_profile.name

  #AWS-0028 Fix: IMDSv2 .............SSRF attack prevention 
  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  #AWS-0131 Fix: encrypt server HDD
  root_block_device {
    encrypted = true
  }

  # सर्व्हर सुरू होताच MySQL Client आणि kubectl आपोआप इन्स्टॉल होतील
  user_data = <<-EOF
              #!/bin/bash
              dnf update -y
              dnf install -y mariadb105
              curl -O https://s3.us-west-2.amazonaws.com/amazon-eks/1.30.0/2024-05-12/bin/linux/amd64/kubectl
              chmod +x ./kubectl
              mv ./kubectl /usr/local/bin/
              EOF

  tags = {
    Name    = "foodi-ind-wfh-bastion"
    Role    = "WFH-Developer-Access"
    Project = "Foodi-Ind"
  }
}