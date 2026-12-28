# ---------------------------------------------------------------------------
# outputs.tf — the inventory contract, same fields as terraform/ocpvirt.
# register_hosts.yml, provision_artifacts.yml and teardown_aws.yml read these.
#
# http, not https: there is no Route in front to terminate TLS.
# ---------------------------------------------------------------------------

locals {
  # Behind the firewall a server is reached at the firewall's outside address.
  # Beside a BIG-IP or an Infoblox each server has a fixed address of its own (#1028).
  linux_hosts = [for i, vm in aws_instance.linux :
    var.firewall_enabled ? aws_eip.firewall["outside"].public_dns :
    var.bigip_enabled ? aws_eip.bigip_web[i].public_dns :
    var.infoblox_enabled ? aws_eip.infoblox_web[i].public_dns : vm.public_dns
  ]
  web_urls     = [for h in concat(local.linux_hosts, aws_instance.windows[*].public_dns) : "http://${h}"]
  ssh_commands = [for h in local.linux_hosts : "ssh ${var.linux_admin_username}@${h}"]
}

output "linux_inventory" {
  description = "One entry per VM, for AAP host registration."
  value = [
    for i, vm in aws_instance.linux : {
      host           = local.linux_hosts[i]
      ansible_host   = local.linux_hosts[i]
      private_ip     = vm.private_ip # the BIG-IP pool member address
      ansible_user   = var.linux_admin_username
      vm_name        = local.vm_names[i]
      vm_role        = var.vm_role
      vm_index       = i + 1
      vm_size_tier   = var.vm_size_tier
      vm_size_chosen = vm.instance_type
      # Unique per build, and the name that works in a browser and over SSH (#938).
      aap_host_name = local.linux_hosts[i]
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
    host          = aws_eip.bigip_admin[0].public_dns
    admin_url     = "https://${aws_eip.bigip_admin[0].public_dns}:8443"
    private_ip    = local.bigip_private_ip
    vip_private   = local.bigip_vip
    vip_host      = aws_eip.bigip[0].public_dns
    vip_public    = aws_eip.bigip[0].public_ip
    vip_url       = "https://${aws_eip.bigip[0].public_dns}"
    instance_type = aws_instance.bigip[0].instance_type
    image         = data.aws_ami.bigip[0].name
  } : null
}

output "firewall" {
  description = "The Palo Alto firewall, or null. The private addresses are what its interfaces and rules use."
  value = var.firewall_enabled ? {
    host            = aws_eip.firewall["mgmt"].public_dns
    admin_url       = "https://${aws_eip.firewall["mgmt"].public_dns}"
    outside_host    = aws_eip.firewall["outside"].public_dns
    outside_private = local.fw_ips.outside
    outside_gateway = cidrhost(local.fw_cidrs.outside, 1)
    inside_private  = local.fw_ips.inside
    server_private  = local.fw_server_ip
    instance_type   = aws_instance.firewall[0].instance_type
    image           = data.aws_ami.firewall[0].name
  } : null
}

output "infoblox" {
  description = "The Infoblox appliance, or null."
  value = var.infoblox_enabled ? {
    host          = aws_eip.infoblox[0].public_dns
    admin_url     = "https://${aws_eip.infoblox[0].public_dns}"
    public_ip     = aws_eip.infoblox[0].public_ip
    private_ip    = local.ib_ips.lan1
    instance_type = aws_instance.infoblox[0].instance_type
    model         = var.infoblox_model
    image         = data.aws_ami.infoblox[0].name
  } : null
}

# "terraform output -json" prints this in the clear, so read it under no_log.
output "infoblox_first_password" {
  description = "The admin password the appliance starts with, or null. Replaced during the build, so useless afterwards."
  value       = local.ib_first_pass
  sensitive   = true
}
