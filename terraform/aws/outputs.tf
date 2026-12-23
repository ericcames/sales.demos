# ---------------------------------------------------------------------------
# outputs.tf — the inventory contract, same fields as terraform/ocpvirt.
# register_hosts.yml, provision_artifacts.yml and teardown_aws.yml read these.
#
# http, not https: there is no Route in front to terminate TLS.
# ---------------------------------------------------------------------------

locals {
  web_urls     = [for i in concat(aws_instance.linux, aws_instance.windows) : "http://${i.public_dns}"]
  ssh_commands = [for i in aws_instance.linux : "ssh ${var.linux_admin_username}@${i.public_dns}"]
}

output "linux_inventory" {
  description = "One entry per VM, for AAP host registration."
  value = [
    for i, vm in aws_instance.linux : {
      host           = vm.public_dns
      ansible_host   = vm.public_dns
      private_ip     = vm.private_ip # the BIG-IP pool member address
      ansible_user   = var.linux_admin_username
      vm_name        = local.vm_names[i]
      vm_role        = var.vm_role
      vm_index       = i + 1
      vm_size_tier   = var.vm_size_tier
      vm_size_chosen = vm.instance_type
      # Unique per build, and the name that works in a browser and over SSH (#938).
      aap_host_name = vm.public_dns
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
  description = "The same, for Windows VMs."
  value = [
    for i, vm in aws_instance.windows : {
      host                   = vm.public_dns
      ansible_host           = vm.public_dns
      ansible_user           = var.windows_admin_username
      vm_name                = local.vm_names[i]
      vm_role                = var.vm_role
      vm_index               = i + 1
      vm_size_tier           = var.vm_size_tier
      vm_size_chosen         = vm.instance_type
      aap_host_name          = vm.public_dns
      web_url                = local.web_urls[i]
      golden_image_source    = ""
      golden_image_cis_level = ""
    }
  ]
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
  value       = data.aws_ami.os.name
}

output "bigip" {
  description = "The BIG-IP, or null. vip_private is what the virtual server listens on; vip_public is what a browser opens."
  value = var.bigip_enabled ? {
    host          = aws_instance.bigip[0].public_dns
    admin_url     = "https://${aws_instance.bigip[0].public_dns}:8443"
    private_ip    = local.bigip_private_ip
    vip_private   = local.bigip_vip
    vip_host      = aws_eip.bigip[0].public_dns
    vip_public    = aws_eip.bigip[0].public_ip
    vip_url       = "https://${aws_eip.bigip[0].public_dns}"
    instance_type = aws_instance.bigip[0].instance_type
    image         = data.aws_ami.bigip[0].name
  } : null
}
