# The same output names as ../ocpvirt, so tasks/terraform_ocpvirt.yml,
# tasks/register_hosts.yml and tasks/teardown_ocpvirt.yml read this root
# unchanged (#996).

output "os_type" {
  value = var.os_type
}

output "namespace" {
  value = var.namespace
}

output "linux_inventory" {
  description = "The IdM server, for AAP host registration."
  # A STABLE AAP HOST NAME, the server's IdM FQDN. Demo VMs carry a per-build
  # random id in theirs; this server is infrastructure, there is one per
  # environment, and its IdM name is what people will recognise. The module's
  # name would also end in a bare "." here, because the apps domain is "".
  value = [
    for h in module.vm.linux_inventory : merge(h, {
      aap_host_name = "${h.vm_name}.${var.idm_domain}"
      web_url       = null
      cockpit_url   = null
    })
  ]
}

output "windows_inventory" {
  description = "The AD domain controller, for AAP host registration (#1022). Its AAP name is its AD FQDN, for the reason given above."
  value = [
    for h in module.vm.windows_inventory : merge(h, {
      aap_host_name = "${h.vm_name}.${var.ad_domain}"
      web_url       = null
    })
  ]
}

output "web_urls" {
  value = []
}

output "cockpit_urls" {
  value = []
}

output "ssh_commands" {
  value = module.vm.ssh_commands
}

output "memory_budget" {
  value = module.vm.memory_budget
}

output "idm_ui_url" {
  description = "The IdM web UI through the proxy (#998), or null when there is no apps domain."
  value       = local.ui_proxy ? "https://${local.ui_host}/ipa/ui/" : null
}
