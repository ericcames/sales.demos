# ---------------------------------------------------------------------------
# main.tf — two Azure VMs for the network lab (#1071).
#
#   netlab        runs containerlab: four virtual routers in containers
#   netlab-node   an AAP execution node, so jobs run beside the routers
#
# WHO MAY CONNECT, and there is no wider setting:
#   the lab server and its routers   the presenter's address, and netlab-node
#                                    over the private network
#   the execution node               AAP (SSH and the AAP mesh port), and the
#                                    presenter (SSH)
#
# The lab server follows gitlab.com/redhatautomation/containerlab_azure. This is
# separate from terraform/azure because that module opens port 80 to the
# internet and SSH to everyone by default.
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

# Azure's built-in rules refuse everything else from the internet and allow
# traffic inside the virtual network, which holds only these two VMs.
resource "azurerm_network_security_group" "netlab" {
  name                = local.prefix
  location            = local.location
  resource_group_name = local.rg
  tags                = local.tags

  security_rule {
    name                       = "lab-from-presenter"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    source_address_prefix      = var.laptop_cidr
    destination_port_ranges    = ["22", "2322-2325", "2424", "8080"]
    destination_address_prefix = "*"
  }

  lifecycle { ignore_changes = [tags] }
}

resource "azurerm_network_security_group" "node" {
  name                = "${local.prefix}-node"
  location            = local.location
  resource_group_name = local.rg
  tags                = local.tags

  security_rule {
    name                       = "ssh-and-mesh-from-aap"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    source_address_prefix      = var.aap_cidr
    destination_port_ranges    = ["22", "27199"]
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "ssh-from-presenter"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    source_address_prefix      = var.laptop_cidr
    destination_port_range     = "22"
    destination_address_prefix = "*"
  }

  lifecycle { ignore_changes = [tags] }
}

locals {
  # size, disk and firewall of each VM. The names are also the DNS prefixes.
  vms = {
    netlab      = { size = var.lab_vm_size, disk_gb = 128, nsg = azurerm_network_security_group.netlab.id }
    netlab-node = { size = var.node_vm_size, disk_gb = 64, nsg = azurerm_network_security_group.node.id }
  }
}

# Static, so the names and addresses survive a stop.
resource "azurerm_public_ip" "vm" {
  for_each            = local.vms
  name                = "sales-demos-${var.environment}-${each.key}"
  location            = local.location
  resource_group_name = local.rg
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = "${each.key}-${random_string.dns.result}"
  tags                = local.tags
  lifecycle { ignore_changes = [tags] }
}

resource "azurerm_network_interface" "vm" {
  for_each            = local.vms
  name                = "sales-demos-${var.environment}-${each.key}"
  location            = local.location
  resource_group_name = local.rg
  tags                = local.tags

  ip_configuration {
    name                          = "primary"
    subnet_id                     = azurerm_subnet.netlab.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.vm[each.key].id
  }

  lifecycle { ignore_changes = [tags] }
}

resource "azurerm_network_interface_security_group_association" "vm" {
  for_each                  = local.vms
  network_interface_id      = azurerm_network_interface.vm[each.key].id
  network_security_group_id = each.value.nsg
}

resource "azurerm_linux_virtual_machine" "vm" {
  for_each                        = local.vms
  name                            = each.key
  location                        = local.location
  resource_group_name             = local.rg
  size                            = each.value.size
  admin_username                  = "cloud-user"
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.vm[each.key].id]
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
    name                 = each.key
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
    disk_size_gb         = each.value.disk_gb
  }

  lifecycle { ignore_changes = [source_image_reference, admin_ssh_key, tags] }

  # No port may be reachable before its rules are attached.
  depends_on = [azurerm_network_interface_security_group_association.vm]
}
