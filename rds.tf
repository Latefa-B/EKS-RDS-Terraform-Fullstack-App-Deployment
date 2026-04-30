# --- AWS RDS Database ---
# Explanation: This defines our PostgreSQL database instance.
resource "aws_db_instance" "postgres_db" {
  identifier           = "my-flask-app-db" # Unique name for the database instance
  engine               = "postgres"
  engine_version       = "13.22" # Specify a PostgreSQL version
  instance_class       = "db.t3.micro" # Free tier eligible, but check limits!
  allocated_storage    = 20 # GB of storage
  db_name              = "mydatabase" # Name of the database inside PostgreSQL
  username             = "myuser"
  password             = "mypassword" # IMPORTANT: Use a strong, random password in production!
  # Explanation: Connects the database to our VPC and subnets.
  db_subnet_group_name = aws_db_subnet_group.db_subnet_group.name
  # Explanation: Associates the database with its security group.
  vpc_security_group_ids = [aws_security_group.db_sg.id]
  skip_final_snapshot  = true # For labs, skip final snapshot on deletion
  publicly_accessible  = false # IMPORTANT: Databases should almost never be publicly accessible!
  tags = {
    Name = "my-flask-app-db"
  }
}

# Explanation: Defines a DB Subnet Group. This is a collection of subnets
# that RDS can use to deploy your database instance in multiple AZs for high availability.
resource "aws_db_subnet_group" "db_subnet_group" {
  name       = "my-flask-app-db-subnet-group"
  # Explanation: Use the same public subnets as our EKS cluster nodes.
  subnet_ids = aws_subnet.public_subnets[*].id
  tags = {
    Name = "my-flask-app-db-subnet-group"
  }
}

# Explanation: Security Group for the RDS database.
# It will only allow traffic from our EKS worker nodes.
resource "aws_security_group" "db_sg" {
  name        = "${var.cluster_name}-db-sg"
  description = "Security group for RDS database"
  vpc_id      = aws_vpc.eks_vpc.id # Reference the VPC created for EKS

  # Explanation: Allow inbound traffic on PostgreSQL port (5432)
  # ONLY from the EKS worker node security group.
  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    # Explanation: This is crucial! It restricts access to only Pods running on EKS worker nodes.
    security_groups = [aws_security_group.eks_worker_sg.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"] # Allow all outbound from DB (e.g., for updates)
  }

  tags = {
    Name = "${var.cluster_name}-db-sg"
  }
}

