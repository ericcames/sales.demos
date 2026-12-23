# ---------------------------------------------------------------------------
# outputs.tf — the inventory contract, same fields as terraform/ocpvirt.
# register_hosts.yml, provision_artifacts.yml and teardown_aws.yml read these.
#
# http, not https: there is no Route in front to terminate TLS.
# ---------------------------------------------------------------------------

locals {
  web_urls     = [for i in aws_instance.linux : "http://${i.public_dns}"]
  ssh_commands = [for i in aws_instance.linux : "ssh ${var.linux_admin_username}@${i.public_dns}"]
}

output "linux_inventory" {
  description = "One entry per VM, for AAP host registration."
  value = [
    for i, vm in aws_instance.linux : {
      host           = vm.public_dns
      ansible_host   = vm.public_dns
      ansible_user   = var.linux_admin_username
      vm_name        = local.vm_names[i]
      vm_role        = var.vm_role
      vm_index       = i + 1
      vm_size_tier   = var.vm_size_tier
      vm_size_chosen = vm.instance_type
      aap_host_name  = "${local.vm_names[i]}-${random_id.linux_instance[i].hex}.${var.environment}.${var.aws_region}.aws"
      web_url        = local.web_urls[i]
      cockpit_url    = null
      ssh_command    = local.ssh_commands[i]
      # Empty, so the demo page does not claim our CIS golden image.
      golden_image_source    = ""
      golden_image_cis_level = ""
    }
  ]
}

output "windows_inventory" {
  description = "Always empty: this module builds linux only."
  value       = []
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

output "ami_name" {
  description = "Newest matching marketplace image. A VM built earlier keeps its own."
  value       = data.aws_ami.rhel9.name
}
