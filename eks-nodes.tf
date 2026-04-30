# Security Group for Worker Nodes
resource "aws_security_group" "eks_worker_sg" {
  name        = "${var.cluster_name}-worker-sg"
  description = "Security group for EKS worker nodes"
  vpc_id      = aws_vpc.eks_vpc.id

  ingress {
    from_port       = 9443
    to_port         = 9443
    protocol        = "tcp"
    security_groups = [aws_security_group.eks_cluster_sg.id]
  }

  ingress {
    from_port = 0
    to_port   = 0
    protocol  = "-1"
    self      = true
  }

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  dynamic "ingress" {
    for_each = var.key_pair_name != "" ? [1] : []
    content {
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.cluster_name}-worker-sg"
  }
}

# Data source for latest EKS worker AMI
data "aws_ami" "eks_worker_ami" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["amazon-eks-node-${aws_eks_cluster.eks_cluster.version}-v*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# User data for worker nodes
locals {
  eks_node_user_data = <<-EOF
    #!/bin/bash
    set -o xtrace
    /etc/eks/bootstrap.sh ${var.cluster_name} --kubelet-extra-args '--node-labels=node.kubernetes.io/lifecycle=OnDemand'
    /usr/bin/yum install -y amazon-efs-utils
  EOF
}

# Launch Template
resource "aws_launch_template" "eks_worker_lt" {
  name_prefix             = "${var.cluster_name}-worker-lt-"
  image_id                = data.aws_ami.eks_worker_ami.id
  instance_type           = var.instance_type
  key_name                = var.key_pair_name
  vpc_security_group_ids  = [aws_security_group.eks_worker_sg.id]
  user_data               = base64encode(local.eks_node_user_data)

  iam_instance_profile {
    name = aws_iam_instance_profile.eks_node_instance_profile.name
  }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size = 20
      volume_type = "gp2"
    }
  }

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name                               = "${var.cluster_name}-worker"
      "kubernetes.io/cluster/${var.cluster_name}" = "owned"
    }
  }

  tag_specifications {
    resource_type = "volume"
    tags = {
      Name = "${var.cluster_name}-worker-volume"
    }
  }
}

# Auto Scaling Group
resource "aws_autoscaling_group" "eks_worker_asg" {
  name                = "${var.cluster_name}-worker-asg"
  vpc_zone_identifier = aws_subnet.public_subnets[*].id
  desired_capacity    = var.desired_nodes
  max_size            = var.desired_nodes + 1
  min_size            = 1

  launch_template {
    id      = aws_launch_template.eks_worker_lt.id
    version = "$Latest"
  }

  tag {
    key                 = "kubernetes.io/cluster/${var.cluster_name}"
    value               = "owned"
    propagate_at_launch = true
  }

  tag {
    key                 = "Name"
    value               = "${var.cluster_name}-worker"
    propagate_at_launch = true
  }
}
