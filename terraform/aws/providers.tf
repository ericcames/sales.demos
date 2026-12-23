# ---------------------------------------------------------------------------
# providers.tf — credentials come from AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY
# in the environment, set by playbooks/tasks/terraform_aws.yml. They are never
# Terraform variables, so they never reach the plan or the state.
# ---------------------------------------------------------------------------

terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    # Unused since #938. State written before then still lists it, and terraform
    # needs the provider to destroy it.
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      "sales-demos:managed-by"  = "terraform"
      "sales-demos:environment" = var.environment
      "sales-demos:role"        = var.vm_role
      "sales-demos:os-type"     = var.os_type
    }
  }
}
