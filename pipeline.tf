# --- S3 Bucket for CodePipeline Artifacts ---
# Explanation: CodePipeline needs an S3 bucket to store artifacts between stages (e.g., source code, build output).
resource "aws_s3_bucket" "codepipeline_artifacts" {
  bucket = "${var.cluster_name}-codepipeline-artifacts-${data.aws_caller_identity.current.account_id}" # Unique bucket name
  acl    = "private" # Keep it private

  versioning {
    enabled = true # Keep versions of artifacts
  }

  tags = {
    Name = "${var.cluster_name}-codepipeline-artifacts"
  }
}

# Explanation: Public access block for the S3 bucket (important for security).
resource "aws_s3_bucket_public_access_block" "codepipeline_artifacts_block" {
  bucket = aws_s3_bucket.codepipeline_artifacts.id

  block_public_acls       = true
  block_public_dre_grants = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# --- IAM Role for CodePipeline ---
# Explanation: This role grants CodePipeline permissions to interact with S3, CodeBuild, and EKS.
resource "aws_iam_role" "codepipeline_role" {
  name = "${var.cluster_name}-codepipeline-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "codepipeline.amazonaws.com"
        }
      },
    ]
  })
}

resource "aws_iam_role_policy" "codepipeline_policy" {
  name = "${var.cluster_name}-codepipeline-policy"
  role = aws_iam_role.codepipeline_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "s3:GetObject",
          "s3:GetObjectVersion",
          "s3:GetBucketVersioning",
          "s3:PutObject",
          "s3:ListBucket"
        ]
        Effect   = "Allow"
        Resource = [
          aws_s3_bucket.codepipeline_artifacts.arn,
          "${aws_s3_bucket.codepipeline_artifacts.arn}/*"
        ]
      },
      {
        Action = [
          "codebuild:StartBuild",
          "codebuild:BatchGetBuilds",
          "codebuild:StopBuild"
        ]
        Effect   = "Allow"
        Resource = aws_codebuild_project.app_build.arn # Allow starting our CodeBuild project
      },
      {
        Action = [
          "iam:PassRole" # Required to pass CodeBuild role to CodeBuild
        ]
        Effect   = "Allow"
        Resource = aws_iam_role.codebuild_role.arn
      },
      {
        Action = [ # Required for CodePipeline to update EKS (via kubectl/helm)
          "eks:DescribeCluster"
        ]
        Effect   = "Allow"
        Resource = aws_eks_cluster.eks_cluster.arn
      }
    ]
  })
}

# --- IAM Role for CodeBuild (Update from Lab 6) ---
# Explanation: We need to update the CodeBuild role to allow it to interact with EKS for kubeconfig.
# Find your existing `aws_iam_role_policy "codebuild_policy"` and add the EKS permissions.
# Or, if you prefer, define a new policy for EKS interaction.
resource "aws_iam_role_policy" "codebuild_eks_policy" {
  name = "${var.cluster_name}-codebuild-eks-policy"
  role = aws_iam_role.codebuild_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "eks:DescribeCluster",
          "eks:ListClusters"
        ]
        Effect   = "Allow"
        Resource = aws_eks_cluster.eks_cluster.arn
      },
      {
        # Explanation: Allow CodeBuild to assume the EKS worker node role for kubectl/helm commands.
        # This is crucial for CodeBuild to deploy to EKS.
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Resource = aws_iam_role.eks_node_role.arn # The role attached to EKS worker nodes
      }
    ]
  })
}

# --- AWS CodePipeline ---
# Explanation: Defines our CI/CD pipeline.
resource "aws_codepipeline" "app_pipeline" {
  name     = "${var.cluster_name}-app-pipeline"
  role_arn = aws_iam_role.codepipeline_role.arn

  artifact_store {
    location = aws_s3_bucket.codepipeline_artifacts.bucket
    type     = "S3"
  }

  # --- Source Stage ---
  stage {
    name = "Source"
    action {
      name             = "Source"
      category         = "Source"
      owner            = "ThirdParty"
      provider         = "GitHub"
      version          = "1"
      output_artifacts = ["SourceOutput"] # Name of the artifact produced by this stage

      configuration = {
        Owner      = var.github_repo_owner # Your GitHub username/organization
        Repo       = var.github_repo_name  # Your GitHub repository name
        Branch     = var.github_branch     # The branch to monitor (e.g., main)
        PollForSourceChanges = false # Recommended: Use webhooks for faster triggers
        # Explanation: This is a connection to GitHub. You'll need to create this in AWS Console.
        # Go to CodePipeline -> Settings -> Connections.
        ConnectionArn = var.github_connection_arn # <<< REPLACE THIS!
      }
    }
  }

  # --- Build Stage ---
  stage {
    name = "Build"
    action {
      name            = "BuildDockerAndHelm"
      category        = "Build"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      input_artifacts = ["SourceOutput"]
      output_artifacts = ["BuildOutput"] # Name of the artifact produced by this stage

      configuration = {
        ProjectName = aws_codebuild_project.app_build.name # Reference our CodeBuild project
      }
    }
  }

  # --- Deploy Stage ---
  stage {
    name = "Deploy"
    action {
      name            = "DeployToEKS"
      category        = "Deploy"
      owner           = "AWS"
      provider        = "CodeBuild" # Use CodeBuild again for deployment commands
      version         = "1"
      input_artifacts = ["BuildOutput"] # Input is the Helm chart package from Build stage

      configuration = {
        ProjectName = aws_codebuild_project.deploy_to_eks_build.name # Reference our new deploy CodeBuild project
      }
    }
  }

  tags = {
    Name = "${var.cluster_name}-app-pipeline"
  }
}

# --- AWS CodeBuild Project for Deployment (New) ---
# Explanation: This is a separate CodeBuild project specifically for the deployment stage.
# It will use 'helm upgrade' to deploy our application to EKS.
resource "aws_codebuild_project" "deploy_to_eks_build" {
  name          = "${var.cluster_name}-deploy-to-eks-build"
  description   = "Deploys Helm Chart to EKS cluster"
  service_role  = aws_iam_role.codebuild_role.arn # Reusing the same CodeBuild role
  build_timeout = "10" # minutes

  source {
    type = "CODEPIPELINE" # Source is from CodePipeline artifact
    buildspec = <<-EOF
                version: 0.2
                phases:
                  install:
                    runtime-versions:
                      python: 3.9 # For aws cli and any python scripting
                    commands:
                      - echo "Installing kubectl and Helm..."
                      - curl -LO https://storage.googleapis.com/kubernetes-release/release/$(curl -s https://storage.googleapis.com/kubernetes-release/release/stable.txt)/bin/linux/amd64/kubectl
                      - chmod +x ./kubectl
                      - mv ./kubectl /usr/local/bin/kubectl
                      - curl -fsSL -o get_helm.sh https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3
                      - chmod 700 get_helm.sh
                      - ./get_helm.sh
                      - echo "Configuring kubectl for EKS..."
                      # Pass AWS_DEFAULT_REGION and EKS_CLUSTER_NAME from CodeBuild env vars
                      - aws eks update-kubeconfig --name $EKS_CLUSTER_NAME --region $AWS_DEFAULT_REGION
                      # Add the EKS worker node role to authenticator config if using
                      # This is crucial for CodeBuild to have permissions to deploy to EKS
                      - kubectl config use-context arn:aws:eks:$AWS_DEFAULT_REGION:$AWS_ACCOUNT_ID:cluster/$EKS_CLUSTER_NAME
                      - kubectl config set-context --current --namespace default # Or your target namespace

                  build:
                    commands:
                      - echo "Extracting Helm Chart artifact..."
                      - tar -xzf BuildOutput/my-flask-app.tgz -C /tmp/
                      - ls -l /tmp/my-flask-chart # Verify extraction
                      - echo "Deploying Helm Chart to EKS..."
                      # Helm upgrade command. 'my-flask-app-release' is the release name.
                      # Use --install to install if not present, --atomic for atomic upgrades.
                      - helm upgrade my-flask-app-release /tmp/my-flask-chart --install --atomic --wait --timeout 5m
                      - echo "Helm deployment complete!"
                EOF
  }

  environment {
    compute_type                = "BUILD_GENERAL1_SMALL"
    image                       = "aws/codebuild/standard:6.0" # Or a newer image with Docker/Kubectl/Helm pre-installed
    type                        = "LINUX_CONTAINER"
    privileged_mode             = true # Required for Docker build, and potentially for some Helm operations
    environment_variable {
      name  = "ECR_REPOSITORY_URI"
      value = aws_ecr_repository.app_repo.repository_url # From Lab 6
    }
    environment_variable {
      name  = "EKS_CLUSTER_NAME"
      value = aws_eks_cluster.eks_cluster.name # From Lab 14
    }
    environment_variable {
      name  = "AWS_ACCOUNT_ID"
      value = data.aws_caller_identity.current.account_id # Current AWS Account ID
    }
    environment_variable {
      name  = "AWS_DEFAULT_REGION"
      value = var.aws_region
    }
  }

  logs_config {
    cloudwatch_logs {
      group_name  = "/aws/codebuild/${var.codebuild_deploy_project_name}"
      stream_name = "build-log-stream"
    }
  }

  tags = {
    Name = "${var.cluster_name}-deploy-to-eks-build"
  }
}

# Update variables.tf with new variables

