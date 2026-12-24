# ---------------------------------------------------------------------------
# providers.tf — credentials come from ARM_SUBSCRIPTION_ID, ARM_TENANT_ID,
# ARM_CLIENT_ID and ARM_CLIENT_SECRET in the environment, set by
# playbooks/tasks/azure_terraform_init.yml. They are never Terraform variables,
# so they never reach the plan or the state.
# ---------------------------------------------------------------------------

terraform {
  required_version = ">= 1.6"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "azurerm" {
  # An RHDP service principal owns one resource group, not the subscription, so
  # it may not register resource providers.
  resource_provider_registrations = "none"

  features {}
}
