# ---------------------------------------------------------------------------
# providers.tf — this root's own kubernetes provider (#998).
#
# The child module in main.tf configures its own provider for the VM. This
# root needs one too, for the web UI proxy in ui_proxy.tf. It takes the same
# three auth inputs, so both always talk to the same cluster as the same user.
# ---------------------------------------------------------------------------

terraform {
  # 1.9 for a validation that reads another variable (variables.tf, os_type).
  required_version = ">= 1.9"

  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.30"
    }
  }
}

provider "kubernetes" {
  config_path = var.kubeconfig_path != "" ? var.kubeconfig_path : null

  host     = var.openshift_api_url != "" ? var.openshift_api_url : null
  token    = var.openshift_api_token != "" ? var.openshift_api_token : null
  insecure = var.openshift_insecure
}
