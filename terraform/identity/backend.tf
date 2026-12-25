# State lives in the cluster, like terraform/ocpvirt: a Secret named
# tfstate-default-<secret_suffix> in the long-lived sales-demos-tfstate
# namespace. The suffix is passed at init time, and for this root it is
# `<env>-identity-idm` (#996), and `<env>-identity-ad` for the AD domain
# controller when it lands.
#
# THAT NAME IS WHAT KEEPS IDM OUT OF THE NIGHTLY SWEEP. teardown.yml with
# all_roles=true destroys every state matching `<env>-<os>-<role>`
# (`^<env>-linux-[a-z][a-z0-9]{0,7}$` for Linux, `windows` for Windows).
# `<env>-identity-<role>` cannot match it,
# so no exclusion list is needed and none can go stale.
terraform {
  backend "kubernetes" {}
}
