# ---------------------------------------------------------------------------
# main.tf — a self-contained VPC and the demo VMs in it (#244).
#
# ITS OWN VPC because an RHDP AWS open environment has no default one (measured
# 2026-12-22). One per state, so teardown of a role removes everything it made.
# AWS allows 5 VPCs per region by default, which is one per role.
#
# THESE GUESTS HAVE PUBLIC ADDRESSES, unlike the OCP Virt ones. So: SSH is
# key-only, no password is set on the guest, IMDSv2 is required, and Cockpit
# (password login on 9090) is not opened.
# ---------------------------------------------------------------------------

locals {
  tier = yamldecode(file("${path.module}/tiers.yaml")).tiers[var.vm_size_tier]

  # THE NAME FORMULA, matching terraform/ocpvirt/locals.tf. provision_vm.yml
  # predicts these names and asserts they match.
  suffix   = var.name_suffix != "" ? "-${var.name_suffix}" : ""
  vm_names = [for i in range(var.vm_count) : "${var.vm_role}-lnx-${i + 1}${local.suffix}"]
  prefix   = "sales-demos-${var.environment}-${var.vm_role}"
}

# Hourly2 IS LOAD-BEARING. The same owner publishes Access2 images, which are
# bring-your-own-subscription and come with no repositories. Hourly2 includes
# RHUI, so dnf works at first boot and linux_register is not needed.
data "aws_ami" "rhel9" {
  most_recent = true
  owners      = ["309956199498"] # Red Hat

  filter {
    name   = "name"
    values = ["RHEL-9.*_HVM-*-x86_64-*-Hourly2-GP3"]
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

  ingress {
    description = "SSH, key-only"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = var.ssh_allowed_cidrs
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

# Makes the AAP host name unique per build, as terraform/ocpvirt does (#354).
resource "random_id" "linux_instance" {
  count       = var.vm_count
  byte_length = 3
}

resource "aws_instance" "linux" {
  count = var.vm_count

  ami                    = data.aws_ami.rhel9.id
  instance_type          = local.tier.instance_type
  subnet_id              = aws_subnet.demo.id
  vpc_security_group_ids = [aws_security_group.demo.id]

  user_data = <<-EOT
    #cloud-config
    user: ${var.linux_admin_username}
    ssh_pwauth: false
    ssh_authorized_keys:
      - ${var.demo_ssh_public_key}
    hostname: ${local.vm_names[count.index]}
  EOT

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size = local.tier.disk_gb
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
