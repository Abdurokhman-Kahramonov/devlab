# Practice: a tea shop in the cloud, described in code.

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.75.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

# A network of its own.
resource "aws_vpc" "tea" {
  cidr_block = "10.30.0.0/16"
  tags       = { Name = "tea" }
}

# A part of it, in one zone.
resource "aws_subnet" "garden" {
  vpc_id            = aws_vpc.tea.id
  availability_zone = "us-east-1a"
  cidr_block        = "10.30.1.0/24"
}
