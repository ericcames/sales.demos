# ---------------------------------------------------------------------------
# main.tf — a self-contained network and the demo VMs in it (#246).
#
# THE RESOURCE GROUP IS NOT OURS. RHDP creates it with the environment, so it is
# read here and never destroyed. Everything else is one set per state, so
# tearing a role down removes all it made.
#
# THESE GUESTS HAVE PUBLIC ADDRESSES. As on AWS: SSH is key-only, no password is
# set, and Cockpit (password login on 9090) is not opened.
# ---------------------------------------------------------------------------

locals {
  tier = yamldecode(file("${path.module}/tiers.yaml")).tiers[var.vm_size_tier]

  # THE NAME FORMULA, matching terraform/ocpvirt/locals.tf. provision_vm.yml
  # predicts these names and asserts they match.
  suffix   = var.name_suffix != "" ? "-${var.name_suffix}" : ""
  vm_names = [for i in range(var.vm_count) : "${var.vm_role}-lnx-${i + 1}${local.suffix}"]
  prefix   = "sales-demos-${var.environment}-${var.vm_role}"

  # Azure has no provider-wide default tags, so every resource takes these.
  # Each also ignores later tag changes: RHDP adds a cost-center tag of its own,
  # and every run would try to remove it.
  tags = {
    "sales-demos:managed-by"  = "terraform"
    "sales-demos:environment" = var.environment
    "sales-demos:role"        = var.vm_role
    "sales-demos:os-type"     = var.os_type
  }

  location = data.azurerm_resource_group.rhdp.location
  rg       = data.azurerm_resource_group.rhdp.name
}

data "azurerm_resource_group" "rhdp" {
  name = var.azure_resource_group
}

# A public DNS name is shared by everyone in the Azure region, so each build
# needs its own. It is also the server's name in AAP.
resource "random_string" "dns" {
  length  = 6
  upper   = false
  special = false
}

resource "azurerm_virtual_network" "demo" {
  name                = local.prefix
  location            = local.location
  resource_group_name = local.rg
  address_space       = ["10.98.0.0/16"]
  tags                = local.tags

  lifecycle {
    ignore_changes = [tags]
  }
}

resource "azurerm_subnet" "demo" {
  name                 = local.prefix
  resource_group_name  = local.rg
  virtual_network_name = azurerm_virtual_network.demo.name
  address_prefixes     = ["10.98.1.0/24"]
}

resource "azurerm_network_security_group" "demo" {
  name                = local.prefix
  location            = local.location
  resource_group_name = local.rg
  tags                = local.tags

  security_rule {
    name                       = "ssh-key-only"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    source_address_prefixes    = var.ssh_allowed_cidrs
    destination_port_range     = "22"
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "demo-web-page"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    source_address_prefix      = "*"
    destination_port_range     = "80"
    destination_address_prefix = "*"
  }

  lifecycle {
    ignore_changes = [tags]
  }
}

resource "azurerm_subnet_network_security_group_association" "demo" {
  subnet_id                 = azurerm_subnet.demo.id
  network_security_group_id = azurerm_network_security_group.demo.id
}

resource "azurerm_public_ip" "linux" {
  count = var.vm_count

  name                = "${local.prefix}-${count.index + 1}"
  location            = local.location
  resource_group_name = local.rg
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = "${local.vm_names[count.index]}-${random_string.dns.result}"
  tags                = local.tags

  lifecycle {
    ignore_changes = [tags]
  }
}

resource "azurerm_network_interface" "linux" {
  count = var.vm_count

  name                = "${local.prefix}-${count.index + 1}"
  location            = local.location
  resource_group_name = local.rg
  tags                = local.tags

  ip_configuration {
    name                          = "primary"
    subnet_id                     = azurerm_subnet.demo.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.linux[count.index].id
  }

  lifecycle {
    ignore_changes = [tags]
  }
}

# The RedHat marketplace image is pay-as-you-go: it includes RHUI, so dnf works
# at first boot and linux_register is not needed.
resource "azurerm_linux_virtual_machine" "linux" {
  count = var.vm_count

  name                            = local.vm_names[count.index]
  location                        = local.location
  resource_group_name             = local.rg
  size                            = local.tier.vm_size
  admin_username                  = var.linux_admin_username
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.linux[count.index].id]
  tags                            = local.tags

  admin_ssh_key {
    username   = var.linux_admin_username
    public_key = var.demo_ssh_public_key
  }

  source_image_reference {
    publisher = "RedHat"
    offer     = "RHEL"
    sku       = "9-lvm-gen2"
    version   = "latest"
  }

  os_disk {
    name                 = local.vm_names[count.index]
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
    disk_size_gb         = local.tier.disk_gb
  }

  # A changed image or key must not replace a running demo VM.
  lifecycle {
    ignore_changes = [source_image_reference, admin_ssh_key, tags]
  }

  depends_on = [azurerm_subnet_network_security_group_association.demo]
}
