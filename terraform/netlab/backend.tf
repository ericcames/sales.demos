# ---------------------------------------------------------------------------
# backend.tf — Terraform state lives in the OpenShift cluster (#1071).
#
# As terraform/aws/backend.tf, which explains the design and its cost: tear
# Azure down before retiring the cluster. An azurerm backend would need a
# storage account created by hand in every RHDP environment.
#
# secret_suffix is <env>-azure-netlab, which no all_roles sweep matches.
# ---------------------------------------------------------------------------

terraform {
  backend "kubernetes" {}
}
