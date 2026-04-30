# --- AWS ECR Repository ---
# Explanation: This block defines an Elastic Container Registry (ECR) repository.
# ECR is AWS's managed Docker image registry, similar to Docker Hub but private to your AWS account.
resource "aws_ecr_repository" "app_repo" {
  name                 = "my-flask-app-repo"
  image_tag_mutability = "MUTABLE" # Allows 'latest' tag to be overwritten
  # Explanation: Image scanning on push checks for security vulnerabilities in your images.
  image_scanning_configuration {
    scan_on_push = true
  }
  tags = {
    Name = "my-flask-app-repo"
  }
}

# --- IAM Role for CodeBuild ---
# Explanation: CodeBuild needs permissions to access ECR, CloudWatch Logs, etc.
# An IAM Role defines these permissions.
resource "aws_iam_role" "codebuild_role" {
  name = "codebuild-my-flask-app-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "codebuild.amazonaws.com"
        }
      },
    ]
  })
}

# Explanation: This attaches a policy to the IAM Role, giving it specific permissions.
resource "aws_iam_role_policy" "codebuild_policy" {
  role = aws_iam_role.codebuild_role.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Explanation: Allow CodeBuild to push images to our ECR repository.
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:CompleteLayerUpload",
          "ecr:GetDownloadUrlForLayer",
          "ecr:InitiateLayerUpload",
          "ecr:PutImage",
          "ecr:UploadLayerPart"
        ]
        Effect = "Allow"
        Resource = aws_ecr_repository.app_repo.arn
      },
      {
        Action = [
          "secretsmanager:GetSecretValue",
          "secretsmanager:DescribeSecret"
        ]
        Effect = "Allow"
        Resource = "arn:aws:secretsmanager:us-east-1:694862618269:secret:Latefa-B-9b6RiD"
      },
      {
        # Explanation: Allow CodeBuild to get ECR authentication tokens.
        Action = [
          "ecr:GetAuthorizationToken"
        ]
        Effect = "Allow"
        Resource = "*" # This action requires "*" resource
      },
      {
        # Explanation: Allow CodeBuild to write logs to CloudWatch.
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Effect = "Allow"
        Resource = "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/codebuild/${aws_codebuild_project.app_build.name}"
      },
      {
        # Explanation: Allow CodeBuild to read from S3 (if source is S3, or for cache).
        Action = [
          "s3:GetObject",
          "s3:GetObjectVersion",
          "s3:PutObject" # For cache
        ]
        Effect = "Allow"
        Resource = "*" # Adjust if you use specific S3 buckets
      }
    ]
  })
}

# Explanation: Data source to get current AWS account ID for ARN construction.
data "aws_caller_identity" "current" {}

# --- AWS CodeBuild Project ---
# Explanation: This block defines our CodeBuild project.
resource "aws_codebuild_project" "app_build" {
  name          = "my-flask-app-build"
  description   = "Builds and pushes Docker image for my-flask-app"
  service_role  = aws_iam_role.codebuild_role.arn
  build_timeout = "5" # minutes
  source_version = "latefa-branch"

  # Explanation: Defines where CodeBuild gets its source code.
  source {
    type            = "GITHUB" # Or "CODECOMMIT", "S3", etc.
    location        = var.github_repo_url # Defined in variables.tf
    buildspec       = "buildspec.yml" # The file we created in Step 1
    git_clone_depth = 1 # Only clone the latest commit
    report_build_status = true

    git_submodules_config {
      fetch_submodules = false
    }
  }
  # Explanation: Defines the build environment (compute, image).
  environment {
    compute_type                = "BUILD_GENERAL1_SMALL" # Or MEDIUM, LARGE
    image                       = "aws/codebuild/standard:6.0" # A standard CodeBuild image
    type                        = "LINUX_CONTAINER"
    privileged_mode             = true # Required for building Docker images
    # Explanation: Environment variables passed to the build.
    # ECR_REPOSITORY_URI is used in buildspec.yml to know where to push the image.
    environment_variable {
      name  = "ECR_REPOSITORY_URI"
      value = aws_ecr_repository.app_repo.repository_url
    }
  }
  # FIX: Add artifacts block to avoid error
  artifacts {
    type = "NO_ARTIFACTS"
  }
  # Explanation: Where build logs are sent.
  logs_config {
    cloudwatch_logs {
      group_name  = "/aws/codebuild/${var.codebuild_project_name}" # Defined in variables.tf
      stream_name = "build-log-stream"
    }
  }

  tags = {
    Name = "my-flask-app-build"
  }
}
