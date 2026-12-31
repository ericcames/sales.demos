output "lab_fqdn" {
  value = azurerm_public_ip.vm["netlab"].fqdn
}

# What the execution node uses. Dynamic, but Azure keeps it while the VM exists,
# stopped or not.
output "lab_private_ip" {
  value = azurerm_network_interface.vm["netlab"].private_ip_address
}

output "node_fqdn" {
  value = azurerm_public_ip.vm["netlab-node"].fqdn
}

# Read back on the next run, so a run that names no address keeps this one.
output "laptop_cidr" {
  value = var.laptop_cidr
}
