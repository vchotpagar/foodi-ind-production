# 1.Custome VPC for Foodi Ind Production
resource "aws_vpc" "foodi_vpc" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = "true"
  enable_dns_support   = "true"

  tags = {
    name    = "foodi-ind-prod-vpc"
    project = "Foodi-Ind"
  }
}


# 2. Internet Gateway (Public Traffic)

resource "aws_internet_gateway" "foodi_igw" {
  vpc_id = aws_vpc.foodi_vpc.id


  tags = {
    Name = "foodi-ind-igw"
  }
}

# 3. Public Subnets (Load Balancer आणि NAT Gateway साठी)
resource "aws_subnet" "public_subnet_1" {
  vpc_id                  = aws_vpc.foodi_vpc.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = "ap-south-1a"
  map_public_ip_on_launch = true

  tags = {
    Name                                      = "foodi-public-subnet-1a"
    "kubernetes.io/role/elb"                  = "1"
    "kubernetes.io/cluster/foodi-ind-cluster" = "shared"
  }
}

resource "aws_subnet" "public_subnet_2" {
  vpc_id                  = aws_vpc.foodi_vpc.id
  cidr_block              = "10.0.2.0/24"
  availability_zone       = "ap-south-1b"
  map_public_ip_on_launch = true

  tags = {
    Name                                      = "foodi-public-subnet-2b"
    "kubernetes.io/role/elb"                  = "1"
    "kubernetes.io/cluster/foodi-ind-cluster" = "shared"
  }
}

# 4. Private App Subnets (EKS Worker Nodes आणि Containers साठी)
resource "aws_subnet" "private_app_subnet_1" {
  vpc_id            = aws_vpc.foodi_vpc.id
  cidr_block        = "10.0.11.0/24"
  availability_zone = "ap-south-1a"

  tags = {
    Name                                      = "foodi-private-app-1a"
    "kubernetes.io/role/internal-elb"         = "1"
    "kubernetes.io/cluster/foodi-ind-cluster" = "shared"
  }
}

resource "aws_subnet" "private_app_subnet_2" {
  vpc_id            = aws_vpc.foodi_vpc.id
  cidr_block        = "10.0.12.0/24"
  availability_zone = "ap-south-1b"

  tags = {
    Name                                      = "foodi-private-app-2b"
    "kubernetes.io/role/internal-elb"         = "1"
    "kubernetes.io/cluster/foodi-ind-cluster" = "shared"
  }
}

# 5. Private DB Subnets (RDS MySQL डेटाबेस साठी)
resource "aws_subnet" "private_db_subnet_1" {
  vpc_id            = aws_vpc.foodi_vpc.id
  cidr_block        = "10.0.21.0/24"
  availability_zone = "ap-south-1a"

  tags = {
    Name = "foodi-private-db-1a"
  }
}

resource "aws_subnet" "private_db_subnet_2" {
  vpc_id            = aws_vpc.foodi_vpc.id
  cidr_block        = "10.0.22.0/24"
  availability_zone = "ap-south-1b"

  tags = {
    Name = "foodi-private-db-2b"
  }
}



# 6. Elastic IP आणि NAT Gateway (Private Subnets ना Outbound Internet देण्यासाठी)
resource "aws_eip" "nat_eip" {
  domain = "vpc"

  tags = {
    Name = "foodi-nat-eip"
  }
}

resource "aws_nat_gateway" "foodi_nat" {
  allocation_id = aws_eip.nat_eip.id
  subnet_id     = aws_subnet.public_subnet_1.id

  tags = {
    Name = "foodi-ind-nat-gw"
  }

  depends_on = [aws_internet_gateway.foodi_igw]
}

# 7. Public Route Table (Public Subnets -> Internet Gateway)
resource "aws_route_table" "public_rt" {
  vpc_id = aws_vpc.foodi_vpc.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.foodi_igw.id
  }

  tags = {
    Name = "foodi-public-rt"
  }
}

resource "aws_route_table_association" "public_1_assoc" {
  subnet_id      = aws_subnet.public_subnet_1.id
  route_table_id = aws_route_table.public_rt.id
}

resource "aws_route_table_association" "public_2_assoc" {
  subnet_id      = aws_subnet.public_subnet_2.id
  route_table_id = aws_route_table.public_rt.id
}

# 8. Private App Route Table (Private App Subnets -> NAT Gateway)
resource "aws_route_table" "private_app_rt" {
  vpc_id = aws_vpc.foodi_vpc.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.foodi_nat.id
  }

  tags = {
    Name = "foodi-private-app-rt"
  }
}

resource "aws_route_table_association" "private_app_1_assoc" {
  subnet_id      = aws_subnet.private_app_subnet_1.id
  route_table_id = aws_route_table.private_app_rt.id
}

resource "aws_route_table_association" "private_app_2_assoc" {
  subnet_id      = aws_subnet.private_app_subnet_2.id
  route_table_id = aws_route_table.private_app_rt.id
}

# 9. Private DB Route Table (पूर्णपणे Isolated - कोणताही Internet रस्ता नाही!)
resource "aws_route_table" "private_db_rt" {
  vpc_id = aws_vpc.foodi_vpc.id

  tags = {
    Name = "foodi-private-db-rt"
  }
}

resource "aws_route_table_association" "private_db_1_assoc" {
  subnet_id      = aws_subnet.private_db_subnet_1.id
  route_table_id = aws_route_table.private_db_rt.id
}

resource "aws_route_table_association" "private_db_2_assoc" {
  subnet_id      = aws_subnet.private_db_subnet_2.id
  route_table_id = aws_route_table.private_db_rt.id
}