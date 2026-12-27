# Acme's shop window: the network, the load balancer and the servers. (Nodira)
# This is only the beginning. The rest is yours, in this file or in others next to it.

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.75.0"
    }
  }
}

# No key stands here: OpenTofu finds yours where `aws` finds it, in ~/.aws.
provider "aws" {
  region = "us-east-1"
}
