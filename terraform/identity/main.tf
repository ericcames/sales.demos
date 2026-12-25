# ===========================================================================
# terraform/identity — the identity servers, as infrastructure (#996).
# ===========================================================================
# Two roles, one per state: the Red Hat IdM server (vm_role=idm, RHEL, state
# `<env>-identity-idm`) and the Active Directory domain controller (vm_role=ad,
# Windows, state `<env>-identity-ad`, #1022). Neither key matches the nightly
# sweep's `<env>-<os>-<role>` pattern, and both live in the identity namespace,
# which teardown.yml refuses to touch.
#
# IdM is not a demo VM. Enrolled guests, AAP's LDAP login and the AD trust all
# depend on it, so it lives as long as the environment, in its own namespace,
# under its own state, and nothing tears it down on a schedule. #990 first
# built it as `provision_vm.yml -e vm_role=idm`, which made it a web server in
# all but name: the nightly sweep deleted it, and it got the demo Routes.
#
# ONE VM DEFINITION, NOT TWO. The VM itself comes from ../ocpvirt as a module:
# the same golden image, instance types, cloud-init, fixed-MAC second NIC and
# idm-ldap Service the #990 work proved. A copy here would be a second VM
# definition to keep in step with CIS image changes, and they would drift.
# What this root adds is the separation: its own state key, its own namespace,
# no demo Routes, and a stable AAP host name.
#
# THE INPUTS MIRROR ../ocpvirt ON PURPOSE. tasks/terraform_ocpvirt.yml and
# tasks/teardown_ocpvirt.yml drive this root unchanged — the same -var list,
# the same outputs — so subscription release, destroy, AAP deregistration and
# state cleanup have one implementation. The inputs that would make this
# anything other than one IdM server or one AD server are pinned by validation in
# variables.tf rather than silently ignored.
#
# THE CHILD MODULE CONFIGURES ITS OWN kubernetes PROVIDER, which makes it a
# "legacy" module: no count, for_each or depends_on on the call below. None is
# needed. Its backend block is ignored, because only the root's backend counts.
# ===========================================================================

module "vm" {
  source = "../ocpvirt"

  openshift_api_url   = var.openshift_api_url
  openshift_api_token = var.openshift_api_token
  openshift_insecure  = var.openshift_insecure
  kubeconfig_path     = var.kubeconfig_path

  namespace    = var.namespace
  os_type      = var.os_type
  vm_role      = var.vm_role
  vm_count     = 1
  vm_size_tier = var.vm_size_tier
  name_suffix  = ""

  available_memory_gb = var.available_memory_gb

  linux_admin_username = var.linux_admin_username
  linux_admin_password = var.linux_admin_password
  demo_ssh_public_key  = var.demo_ssh_public_key

  # Used only by the Windows guest, role ad.
  windows_admin_username = var.windows_admin_username
  windows_admin_password = var.windows_admin_password

  # EMPTY ON PURPOSE. In ../ocpvirt a non-empty apps domain creates the demo
  # `-web` and `-cockpit` Routes and writes a cockpit.conf. IdM serves its own
  # UI over HTTPS on a name only the secondary network resolves, so a demo
  # Route would only reach a redirect to a host nobody outside can resolve.
  openshift_apps_domain = ""

  secondary_network = var.secondary_network
  secondary_ips     = var.secondary_ips
}
