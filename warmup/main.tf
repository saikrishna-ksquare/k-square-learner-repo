# Warm-up: the smallest useful Terraform file. It describes one private
# bucket (a folder in AWS's cloud storage, S3). Terraform builds it for you.

# 1. Which plugin Terraform needs: the AWS one.
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# 2. An input: your AWS account ID. Given by: export TF_VAR_account_id=...
variable "account_id" {
  type = string
}

# 3. Where to build: AWS, in Mumbai.
provider "aws" {
  region = "ap-south-1"
}

# 4. What to build: one bucket. AWS makes new buckets private by default.
resource "aws_s3_bucket" "hello" {
  bucket = "${var.account_id}-hello" # bucket names are unique worldwide

  # tags = { team = "claims" }
}
