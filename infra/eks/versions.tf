terraform {
  required_version = ">= 1.10.0"

  # Partial S3 backend: supply bucket/key/region with `terraform init -backend-config=backend.hcl`.
  # use_lockfile = true gives native S3 state locking (Terraform >= 1.10), no DynamoDB table needed.
  backend "s3" {}

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}
