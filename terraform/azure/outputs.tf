# ---------------------------------------------------------------------------
# outputs.tf — the inventory contract, same fields as terraform/aws.
# register_hosts.yml, provision_artifacts.yml and teardown_azure.yml read these.
#
# http, not https: there is no Route in front to terminate TLS.
# ---------------------------------------------------------------------------

locals {
  fqdns        = azurerm_public_ip.demo[*].fqdn
  web_urls     = [for f in local.fqdns : "http://${f}"]
  ssh_commands = [for f in local.is_windows ? [] : local.fqdns : "ssh ${var.linux_admin_username}@${f}"]
}

output "linux_inventory" {
  description = "One entry per VM, for AAP host registration."
  value = [
    for i, vm in azurerm_linux_virtual_machine.linux : {
      host           = local.fqdns[i]
      ansible_host   = local.fqdns[i]
      private_ip     = vm.private_ip_address
      ansible_user   = var.linux_admin_username
      vm_name        = vm.name
      vm_role        = var.vm_role
      vm_index       = i + 1
      vm_size_tier   = var.vm_size_tier
      vm_size_chosen = vm.size
      # Unique per build, and the name that works in a browser and over SSH.
      aap_host_name = local.fqdns[i]
      web_url       = local.web_urls[i]
      cockpit_url   = null
      ssh_command   = local.ssh_commands[i]
      # Empty, so the demo page does not claim our CIS golden image.
      golden_image_source    = ""
      golden_image_cis_level = ""
    }
  ]
}

output "windows_inventory" {
  description = "The same, for Windows VMs. Waits for WinRM to be set up."
  value = [
    for i, vm in azurerm_windows_virtual_machine.windows : {
      host                   = local.fqdns[i]
      ansible_host           = local.fqdns[i]
      ansible_user           = var.windows_admin_username
      vm_name                = vm.name
      vm_role                = var.vm_role
      vm_index               = i + 1
      vm_size_tier           = var.vm_size_tier
      vm_size_chosen         = vm.size
      aap_host_name          = local.fqdns[i]
      web_url                = local.web_urls[i]
      golden_image_source    = ""
      golden_image_cis_level = ""
    }
  ]
  depends_on = [azurerm_virtual_machine_extension.winrm]
}

output "web_urls" {
  description = "Demo page URLs, one per VM. Nothing answers until the web server is configured."
  value       = local.web_urls
}

output "cockpit_urls" {
  description = "Always empty: Cockpit is not exposed on a public address."
  value       = []
}

output "ssh_commands" {
  description = "SSH commands, one per VM."
  value       = local.ssh_commands
}
