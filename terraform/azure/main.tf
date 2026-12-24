# ---------------------------------------------------------------------------
# main.tf — a self-contained network and the demo VMs in it (#246).
#
# THE RESOURCE GROUP IS NOT OURS. RHDP creates it with the environment, so it is
# read here and never destroyed. Everything else is one set per state, so
# tearing a role down removes all it made.
#
# THESE GUESTS HAVE PUBLIC ADDRESSES. As on AWS: SSH is key-only, no password is
# set on a Linux guest, and Cockpit (password login on 9090) is not opened.
# Windows does log in with a password, so WinRM is open only to AAP, and RDP
# only to an address given at launch (#972).
# ---------------------------------------------------------------------------

locals {
  tier       = yamldecode(file("${path.module}/tiers.yaml")).tiers[var.vm_size_tier]
  is_windows = var.os_type == "windows"

  # THE NAME FORMULA, matching terraform/ocpvirt/locals.tf. provision_vm.yml
  # predicts these names and asserts they match.
  suffix   = var.name_suffix != "" ? "-${var.name_suffix}" : ""
  vm_names = [for i in range(var.vm_count) : "${var.vm_role}-${local.is_windows ? "win" : "lnx"}-${i + 1}${local.suffix}"]
  prefix   = "sales-demos-${var.environment}-${var.vm_role}${local.is_windows ? "-win" : ""}"

  # Azure has no provider-wide default tags, so every resource takes these.
  # Each also ignores later tag changes: RHDP adds a cost-center tag of its own,
  # and every run would try to remove it.
  tags = {
    "sales-demos:managed-by"  = "terraform"
    "sales-demos:environment" = var.environment
    "sales-demos:role"        = var.vm_role
    "sales-demos:os-type"     = var.os_type
  }

  # Who may log in, and how. An empty source list means the rule is left out.
  logins = { for name, rule in {
    ssh-key-only       = { priority = 100, port = "22", from = local.is_windows ? [] : var.ssh_allowed_cidrs }
    winrm-from-aap     = { priority = 120, port = "5986", from = local.is_windows ? var.winrm_allowed_cidrs : [] }
    rdp-from-presenter = { priority = 130, port = "3389", from = local.is_windows ? var.rdp_allowed_cidrs : [] }
  } : name => rule if length(rule.from) > 0 }

  # A teardown passes no password, and the provider refuses an empty one even
  # then. A build cannot use the stand-in: the precondition on the VM checks the
  # real variable.
  windows_password = var.windows_admin_password != "" ? var.windows_admin_password : "Never-used-to-build-0"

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

  dynamic "security_rule" {
    for_each = local.logins
    content {
      name                       = security_rule.key
      priority                   = security_rule.value.priority
      direction                  = "Inbound"
      access                     = "Allow"
      protocol                   = "Tcp"
      source_port_range          = "*"
      source_address_prefixes    = security_rule.value.from
      destination_port_range     = security_rule.value.port
      destination_address_prefix = "*"
    }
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

resource "azurerm_public_ip" "demo" {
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

resource "azurerm_network_interface" "demo" {
  count = var.vm_count

  name                = "${local.prefix}-${count.index + 1}"
  location            = local.location
  resource_group_name = local.rg
  tags                = local.tags

  ip_configuration {
    name                          = "primary"
    subnet_id                     = azurerm_subnet.demo.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.demo[count.index].id
  }

  lifecycle {
    ignore_changes = [tags]
  }
}

# The RedHat marketplace image is pay-as-you-go: it includes RHUI, so dnf works
# at first boot and linux_register is not needed.
resource "azurerm_linux_virtual_machine" "linux" {
  count = local.is_windows ? 0 : var.vm_count

  name                            = local.vm_names[count.index]
  location                        = local.location
  resource_group_name             = local.rg
  size                            = local.tier.vm_size
  admin_username                  = var.linux_admin_username
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.demo[count.index].id]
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

# Microsoft's own image, licence included and patched monthly. It is not CIS
# hardened. 2022, as on the other two platforms.
resource "azurerm_windows_virtual_machine" "windows" {
  count = local.is_windows ? var.vm_count : 0

  name                  = local.vm_names[count.index]
  computer_name         = local.vm_names[count.index]
  location              = local.location
  resource_group_name   = local.rg
  size                  = local.tier.vm_size
  admin_username        = var.windows_admin_username
  admin_password        = local.windows_password
  network_interface_ids = [azurerm_network_interface.demo[count.index].id]
  tags                  = local.tags

  source_image_reference {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = "2022-datacenter-g2"
    version   = "latest"
  }

  # 128, because the image itself is 127.
  os_disk {
    name                 = local.vm_names[count.index]
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
    disk_size_gb         = max(local.tier.disk_gb, 128)
  }

  lifecycle {
    ignore_changes = [source_image_reference, admin_password, tags]

    precondition {
      condition     = length(var.windows_admin_password) >= 14
      error_message = "os_type=windows needs windows_admin_password, 14 characters or more."
    }
    precondition {
      condition     = length(local.vm_names[count.index]) <= 15
      error_message = "A Windows computer name is 15 characters at most. Shorten vm_role or name_suffix."
    }
    precondition {
      condition     = length(var.winrm_allowed_cidrs) > 0 && !contains(var.winrm_allowed_cidrs, "0.0.0.0/0")
      error_message = "winrm_allowed_cidrs must name AAP's address. WinRM is a password login and must not be open to the internet."
    }
  }

  depends_on = [azurerm_subnet_network_security_group_association.demo]
}

# WinRM over HTTPS on 5986 with a self-signed certificate is what the windemo
# group expects, as on AWS. Azure names the computer and creates the login
# itself, so there is no restart, and Terraform returns once this has run.
#
# Encoded, so nothing has to be quoted for two shells. It holds no secret.
resource "azurerm_virtual_machine_extension" "winrm" {
  count = local.is_windows ? var.vm_count : 0

  name                 = "winrm-https"
  virtual_machine_id   = azurerm_windows_virtual_machine.windows[count.index].id
  publisher            = "Microsoft.Compute"
  type                 = "CustomScriptExtension"
  type_handler_version = "1.10"
  tags                 = local.tags

  settings = jsonencode({
    commandToExecute = "powershell -NoProfile -ExecutionPolicy Bypass -EncodedCommand ${textencodebase64(file("${path.module}/winrm_https.ps1"), "UTF-16LE")}"
  })

  lifecycle {
    ignore_changes = [tags]
  }
}
