# ClaimDesk on one small server in AWS, described in code.
# Terraform builds 2 things from this file: a door guard and a server.

# 1. Which plugin Terraform needs: the AWS one (same as the warm-up).
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# 2. Where to build: AWS, in Mumbai.
provider "aws" {
  region = "ap-south-1"
}

# 3. A lookup, not a build: find the newest Ubuntu Linux image in AWS.
#    "data" means "go and find". "resource" means "build".
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical, the company that makes Ubuntu

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

# 4. The guard at the door (AWS calls it a security group).
#    Anything not on the list below is refused.
resource "aws_security_group" "door" {
  name        = "claimdesk-door"
  description = "Who may reach the ClaimDesk server"

  # In: only web traffic (port 80), and only from your own internet address.
  ingress {
    description = "Web page, from my laptop only"
    protocol    = "tcp"
    from_port   = 80
    to_port     = 80
    cidr_blocks = ["${var.my_ip}/32"] # /32 means exactly this one address
  }

  # Out: the server may download what it needs (Docker, the app's code).
  egress {
    description = "Server may go out"
    protocol    = "-1" # -1 means every kind of traffic
    from_port   = 0
    to_port     = 0
    cidr_blocks = ["0.0.0.0/0"] # 0.0.0.0/0 means any address
  }
}

# 5. The server itself.
resource "aws_instance" "claimdesk" {
  ami                         = data.aws_ami.ubuntu.id # the lookup from block 3
  instance_type               = "t3.micro"             # small, allowed on new AWS accounts
  vpc_security_group_ids      = [aws_security_group.door.id]
  associate_public_ip_address = true

  # The server runs this script once, on its first start, to install ClaimDesk.
  # templatefile fills in the two blanks in the script.
  user_data = templatefile("${path.module}/start-app.sh", {
    app_version = var.app_version
    app_env     = var.app_env
  })
  # If the script changes, build a new server (plan shows -/+).
  user_data_replace_on_change = true

  tags = {
    Name = "claimdesk-server"
  }

  lifecycle {
    # A newer Ubuntu image next week must not replace a running server.
    ignore_changes = [ami]
  }
}
