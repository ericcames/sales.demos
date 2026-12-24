# ---------------------------------------------------------------------------
# main.tf — a self-contained VPC and the demo VMs in it (#244).
#
# ITS OWN VPC because an RHDP AWS open environment has no default one (measured
# 2026-12-22). One per state, so teardown of a role removes everything it made.
# AWS allows 5 VPCs per region by default, which is one per role.
#
# THESE GUESTS HAVE PUBLIC ADDRESSES, unlike the OCP Virt ones. So: SSH is
# key-only, no password is set on a Linux guest, IMDSv2 is required, and Cockpit
# (password login on 9090) is not opened. Windows does log in with a password,
# so WinRM is open only to AAP, and RDP only to an address given at launch (#940).
# The exception is a web server behind the Palo Alto: see firewall.tf.
# ---------------------------------------------------------------------------

locals {
  tier       = yamldecode(file("${path.module}/tiers.yaml")).tiers[var.vm_size_tier]
  is_windows = var.os_type == "windows"

  # Same floor as windows_min_disk_gb in terraform/ocpvirt/tiers.yaml.
  disk_gb = local.is_windows ? max(local.tier.disk_gb, 60) : local.tier.disk_gb

  # THE NAME FORMULA, matching terraform/ocpvirt/locals.tf. provision_vm.yml
  # predicts these names and asserts they match.
  suffix   = var.name_suffix != "" ? "-${var.name_suffix}" : ""
  vm_names = [for i in range(var.vm_count) : "${var.vm_role}-${local.is_windows ? "win" : "lnx"}-${i + 1}${local.suffix}"]
  prefix   = "sales-demos-${var.environment}-${var.vm_role}${local.is_windows ? "-win" : ""}"

  image = {
    linux   = { owner = "309956199498", name = "RHEL-9.*_HVM-*-x86_64-*-Hourly2-GP3" } # Red Hat
    windows = { owner = "amazon", name = "Windows_Server-2022-English-Full-Base-*" }
  }[var.os_type]
}

# Hourly2 IS LOAD-BEARING. The same owner publishes Access2 images, which are
# bring-your-own-subscription and come with no repositories. Hourly2 includes
# RHUI, so dnf works at first boot and linux_register is not needed.
#
# Windows is Amazon's own image, licence included and patched monthly. It is
# not CIS hardened.
data "aws_ami" "os" {
  most_recent = true
  owners      = [local.image.owner]

  filter {
    name   = "name"
    values = [local.image.name]
  }
}

# Not every zone sells every type: us-east-1e has no t3.
data "aws_ec2_instance_type_offerings" "zones" {
  location_type = "availability-zone"

  filter {
    name   = "instance-type"
    values = [local.tier.instance_type]
  }
}

resource "aws_vpc" "demo" {
  cidr_block           = "10.99.0.0/16"
  enable_dns_hostnames = true
  tags                 = { Name = local.prefix }
}

resource "aws_internet_gateway" "demo" {
  vpc_id = aws_vpc.demo.id
  tags   = { Name = local.prefix }
}

resource "aws_subnet" "demo" {
  vpc_id                  = aws_vpc.demo.id
  cidr_block              = "10.99.1.0/24"
  availability_zone       = sort(data.aws_ec2_instance_type_offerings.zones.locations)[0]
  map_public_ip_on_launch = true
  tags                    = { Name = local.prefix }
}

resource "aws_route_table" "demo" {
  vpc_id = aws_vpc.demo.id
  tags   = { Name = local.prefix }

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.demo.id
  }
}

resource "aws_route_table_association" "demo" {
  subnet_id      = aws_subnet.demo.id
  route_table_id = aws_route_table.demo.id
}

resource "aws_security_group" "demo" {
  name        = local.prefix
  description = "sales.demos: SSH and HTTP in, everything out"
  vpc_id      = aws_vpc.demo.id
  tags        = { Name = local.prefix }

  dynamic "ingress" {
    for_each = local.is_windows ? [] : [1]
    content {
      description = "SSH, key-only"
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = var.ssh_allowed_cidrs
    }
  }

  dynamic "ingress" {
    for_each = local.is_windows ? [1] : []
    content {
      description = "WinRM over HTTPS, from AAP only"
      from_port   = 5986
      to_port     = 5986
      protocol    = "tcp"
      cidr_blocks = var.winrm_allowed_cidrs
    }
  }

  dynamic "ingress" {
    for_each = local.is_windows && length(var.rdp_allowed_cidrs) > 0 ? [1] : []
    content {
      description = "Remote Desktop, from the presenter only"
      from_port   = 3389
      to_port     = 3389
      protocol    = "tcp"
      cidr_blocks = var.rdp_allowed_cidrs
    }
  }

  # The other demo ports. The server has no public address then, so only what the
  # firewall lets through arrives here.
  dynamic "ingress" {
    for_each = var.firewall_enabled ? setsubtract(local.fw_demo_ports, ["80"]) : []
    content {
      description = "Demo port, through the firewall"
      from_port   = tonumber(ingress.value)
      to_port     = tonumber(ingress.value)
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  ingress {
    description = "Demo web page"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "linux" {
  count = local.is_windows ? 0 : var.vm_count

  ami                    = data.aws_ami.os.id
  instance_type          = local.tier.instance_type
  subnet_id              = var.firewall_enabled ? aws_subnet.firewall["inside"].id : aws_subnet.demo.id
  private_ip             = var.firewall_enabled ? local.fw_server_ip : null
  vpc_security_group_ids = [aws_security_group.demo.id]

  user_data = <<-EOT
    #cloud-config
    user: ${var.linux_admin_username}
    ssh_pwauth: false
    ssh_authorized_keys:
      - ${var.demo_ssh_public_key}
  EOT

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size = local.disk_gb
    volume_type = "gp3"
    encrypted   = true
  }

  tags        = { Name = local.vm_names[count.index] }
  volume_tags = { Name = local.vm_names[count.index] }

  # Red Hat publishes new AMIs regularly. Without this, re-running provision
  # after one lands would replace a running demo VM.
  lifecycle {
    ignore_changes = [ami, user_data]
  }

  depends_on = [aws_route_table_association.demo]
}

# WinRM over HTTPS on 5986 with a self-signed certificate is what the windemo
# group expects. terraform/ocpvirt does the same through sysprep.
#
# WinRM IS STOPPED BEFORE THE RESTART, on purpose. It starts again by itself
# after boot, so AAP cannot log in and then be cut off by the restart.
resource "aws_instance" "windows" {
  count = local.is_windows ? var.vm_count : 0

  ami                    = data.aws_ami.os.id
  instance_type          = local.tier.instance_type
  subnet_id              = aws_subnet.demo.id
  vpc_security_group_ids = [aws_security_group.demo.id]

  user_data = <<-EOT
    <powershell>
    $ErrorActionPreference = 'Continue'
    $name = '${local.vm_names[count.index]}'
    $user = '${var.windows_admin_username}'
    # base64, so no character in the password can break the quoting.
    $plain = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('${base64encode(var.windows_admin_password)}'))
    $password = ConvertTo-SecureString $plain -AsPlainText -Force
    New-LocalUser -Name $user -Password $password -PasswordNeverExpires -AccountNeverExpires
    Add-LocalGroupMember -Group 'Administrators' -Member $user

    # Without this, WinRM refuses every administrator but the built-in one.
    New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name LocalAccountTokenFilterPolicy -Value 1 -PropertyType DWord -Force

    Enable-PSRemoting -Force -SkipNetworkProfileCheck
    $cert = New-SelfSignedCertificate -DnsName $name -CertStoreLocation Cert:\LocalMachine\My
    New-Item -Path 'WSMan:\localhost\Listener' -Transport HTTPS -Address * -CertificateThumbPrint $cert.Thumbprint -Force
    New-NetFirewallRule -DisplayName 'WinRM HTTPS' -Direction Inbound -LocalPort 5986 -Protocol TCP -Action Allow
    Set-Service -Name WinRM -StartupType Automatic
    Stop-Service -Name WinRM -Force

    Rename-Computer -NewName $name -Force
    Restart-Computer -Force
    </powershell>
  EOT

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size = local.disk_gb
    volume_type = "gp3"
    encrypted   = true
  }

  tags        = { Name = local.vm_names[count.index] }
  volume_tags = { Name = local.vm_names[count.index] }

  lifecycle {
    ignore_changes = [ami, user_data]

    precondition {
      condition     = length(var.windows_admin_password) >= 14
      error_message = "os_type=windows needs windows_admin_password, 14 characters or more."
    }
    precondition {
      condition     = length(var.winrm_allowed_cidrs) > 0 && !contains(var.winrm_allowed_cidrs, "0.0.0.0/0")
      error_message = "winrm_allowed_cidrs must name AAP's address. WinRM is a password login and must not be open to the internet."
    }
  }

  depends_on = [aws_route_table_association.demo]
}
