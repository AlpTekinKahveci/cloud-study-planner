terraform {
  required_version = ">= 1.11.0"

  required_providers {
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }

    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.23.0, < 7.0.0"
    }
  }

  backend "gcs" {
    bucket = "project-6d9deaa4-3e6d-4dc4-924-tfstate"
    prefix = "aws"
  }
}

provider "aws" {
  region = "eu-north-1"

  default_tags {
    tags = {
      Project     = "CloudStudyPlanner"
      Environment = "demo"
      ManagedBy   = "Terraform"
    }
  }
}
