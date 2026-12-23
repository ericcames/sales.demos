# ---------------------------------------------------------------------------
# backend.tf — Terraform state lives in the OpenShift cluster (#244).
#
# Same kubernetes backend, same namespace and same partial configuration as
# terraform/ocpvirt/backend.tf, which explains the design. The alternative, S3,
# would need a bucket per RHDP account and boto3 in the EE to create it.
#
# secret_suffix is <env>-aws-<os>-<role>. The provider is in the key so this can
# never collide with the OCP Virt state, <env>-<os>-<role>, and so the OCP Virt
# nightly sweep, which matches on that prefix, never picks these up.
#
# THE COST: if the cluster is lost before the AWS account, the state goes with
# it and the EC2 resources must be removed by hand. Every resource carries the
# tag sales-demos:managed-by=terraform so they can be found.
# ---------------------------------------------------------------------------

terraform {
  backend "kubernetes" {}
}
