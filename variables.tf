# Explanation: The AWS region where the EKS cluster will be deployed.
variable "aws_region" {
  description = "The AWS region to deploy the EKS cluster in"
  type        = string
  default     = "us-east-1"
}

# Explanation: Name for your EKS cluster.
variable "cluster_name" {
  description = "The name of the EKS cluster"
  type        = string
  default     = "my-k8s-cluster"
}

# Explanation: Desired number of worker nodes.
variable "desired_nodes" {
  description = "The desired number of worker nodes for the EKS cluster"
  type        = number
  default     = 2
}

# Explanation: EC2 instance type for worker nodes. 't3.medium' is a good balance.
variable "instance_type" {
  description = "The EC2 instance type for the EKS worker nodes"
  type        = string
  default     = "t3.medium" # t2.medium might be free tier, but t3.medium is often better for K8s
}

# Explanation: CIDR block for the VPC.
variable "vpc_cidr" {
  description = "The CIDR block for the VPC"
  type        = string
  default     = "10.0.0.0/16"
}

# Explanation: Names for public subnets.
variable "public_subnet_cidrs" {
  description = "List of CIDR blocks for public subnets"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24"]
}

# Explanation: This variable holds the name of your SSH key pair in AWS.
# You MUST create an SSH key pair in your AWS account (EC2 -> Key Pairs)
# and provide its name here. This key is used to connect to your EC2 instance.
variable "key_pair_name" {
  description = "The name of the SSH key pair to use for the EC2 instance"
  type        = string
  # IMPORTANT: Replace "your-ssh-key-name" with the actual name of your key pair in AWS!
  default     = "new-key"
}

# Explanation: The URL of your GitHub repository where the application code is.
# IMPORTANT: Replace with your actual GitHub repo URL (e.g., https://github.com/your-username/docker-compose-app.git)
variable "github_repo_url" {
  description = "The URL of the GitHub repository for the application source code"
  type        = string
  default     = "https://github.com/Latefa-B/DevOps-Projects.git" # <<< REPLACE THIS!
}

# Explanation: Name for the CodeBuild project (used for logging).
variable "codebuild_project_name" {
  description = "The name of the CodeBuild project"
  type        = string
  default     = "my-flask-app-build"
}
