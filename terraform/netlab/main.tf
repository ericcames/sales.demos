# ---------------------------------------------------------------------------
# main.tf — one Azure VM that runs containerlab's virtual routers (#1071).
#
# Follows gitlab.com/redhatautomation/containerlab_azure. Separate from
# terraform/azure because that module opens port 80 to the internet and SSH to
# everyone by default. Here EVERY port is open to var.allowed_cidrs only.
# ---------------------------------------------------------------------------

locals {
  prefix   = "sales-demos-${var.environment}-netlab"
  location = data.azurerm_resource_group.rhdp.location
  rg       = data.azurerm_resource_group.rhdp.name
  tags = {
    "sales-demos:managed-by"  = "terraform"
    "sales-demos:environment" = var.environment
    "sales-demos:role"        = "netlab"
  }
}

# RHDP made this group. It is read, never managed.
data "azurerm_resource_group" "rhdp" {
  name = var.azure_resource_group
}

resource "random_string" "dns" {
  length  = 6
  upper   = false
  special = false
}

resource "azurerm_virtual_network" "netlab" {
  name                = local.prefix
  location            = local.location
  resource_group_name = local.rg
  address_space       = ["10.97.0.0/16"]
  tags                = local.tags
  lifecycle { ignore_changes = [tags] }
}

resource "azurerm_subnet" "netlab" {
  name                 = local.prefix
  resource_group_name  = local.rg
  virtual_network_name = azurerm_virtual_network.netlab.name
  address_prefixes     = ["10.97.1.0/24"]
}

resource "azurerm_network_security_group" "netlab" {
  name                = local.prefix
  location            = local.location
  resource_group_name = local.rg
  tags                = local.tags

  security_rule {
    name                       = "host-and-routers-from-aap-and-laptop"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    source_address_prefixes    = var.allowed_cidrs
    destination_port_ranges    = ["22", "2322-2325", "2424"]
    destination_address_prefix = "*"
  }

  lifecycle { ignore_changes = [tags] }
}

resource "azurerm_subnet_network_security_group_association" "netlab" {
  subnet_id                 = azurerm_subnet.netlab.id
  network_security_group_id = azurerm_network_security_group.netlab.id
}

resource "azurerm_public_ip" "netlab" {
  name                = local.prefix
  location            = local.location
  resource_group_name = local.rg
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = "netlab-${random_string.dns.result}"
  tags                = local.tags
  lifecycle { ignore_changes = [tags] }
}

resource "azurerm_network_interface" "netlab" {
  name                = local.prefix
  location            = local.location
  resource_group_name = local.rg
  tags                = local.tags

  ip_configuration {
    name                          = "primary"
    subnet_id                     = azurerm_subnet.netlab.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.netlab.id
  }

  lifecycle { ignore_changes = [tags] }
}

resource "azurerm_linux_virtual_machine" "netlab" {
  name                            = "netlab"
  location                        = local.location
  resource_group_name             = local.rg
  size                            = var.vm_size
  admin_username                  = "cloud-user"
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.netlab.id]
  tags                            = local.tags

  admin_ssh_key {
    username   = "cloud-user"
    public_key = var.demo_ssh_public_key
  }

  source_image_reference {
    publisher = "RedHat"
    offer     = "RHEL"
    sku       = "9-lvm-gen2"
    version   = "latest"
  }

  os_disk {
    name                 = "netlab"
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
    disk_size_gb         = 128
  }

  lifecycle { ignore_changes = [source_image_reference, admin_ssh_key, tags] }

  # The routers' ports must never be reachable before the rules are attached.
  depends_on = [azurerm_subnet_network_security_group_association.netlab]
}

output "fqdn" {
  value = azurerm_public_ip.netlab.fqdn
}
