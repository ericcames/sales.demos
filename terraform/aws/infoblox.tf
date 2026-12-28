# ---------------------------------------------------------------------------
# infoblox.tf — an optional Infoblox NIOS appliance beside the web servers
# (#1058). It serves DNS and IP address management. No DHCP: AWS does not allow it.
#
# TWO NETWORK CARDS, IN THIS ORDER: NIOS takes the first as MGMT and the second
# as LAN1. It will not start with one, and they must be in different subnets of
# the same zone. The admin page, the API, SSH and DNS all answer on LAN1, so
# only LAN1 has a public address.
#
# A TEMPORARY LICENSE, set at first boot, for testing and evaluation. It lasts 60
# days, longer than an RHDP environment. temp_license must name the appliance
# model right after "nios", and the model must suit the instance type.
#
# THE FIRST PASSWORD IS IN THE STATE, AND THAT IS WHY IT MUST NOT LAST. User data
# is the only way to set one, and without it the appliance starts on a public
# address with Infoblox's published default. So this one is random and used once:
# the playbook that builds the appliance replaces it.
# ---------------------------------------------------------------------------

locals {
  ib_count      = var.infoblox_enabled ? 1 : 0
  ib_name       = "${local.prefix}-nios"
  ib_cidrs      = { mgmt = "10.99.6.0/24", lan1 = "10.99.7.0/24" }
  ib_subnets    = var.infoblox_enabled ? local.ib_cidrs : {}
  ib_ips        = { for name, cidr in local.ib_cidrs : name => cidrhost(cidr, 10) }
  ib_first_pass = var.infoblox_enabled ? "Ib-${random_password.infoblox[0].result}" : null
}

data "aws_ami" "infoblox" {
  count       = local.ib_count
  most_recent = true
  owners      = ["aws-marketplace"]

  filter {
    name   = "name"
    values = [var.infoblox_image]
  }
}

data "aws_ec2_instance_type_offerings" "infoblox" {
  count         = local.ib_count
  location_type = "availability-zone"

  filter {
    name   = "instance-type"
    values = [var.infoblox_instance_type]
  }
}

resource "aws_subnet" "infoblox" {
  for_each          = local.ib_subnets
  vpc_id            = aws_vpc.demo.id
  cidr_block        = each.value
  availability_zone = sort(data.aws_ec2_instance_type_offerings.infoblox[0].locations)[0]
  tags              = { Name = "${local.ib_name}-${each.key}" }
}

# LAN1 only. MGMT keeps the VPC's own route table, which has no way out.
resource "aws_route_table_association" "infoblox_lan1" {
  count          = local.ib_count
  subnet_id      = aws_subnet.infoblox["lan1"].id
  route_table_id = aws_route_table.demo.id
}

resource "aws_security_group" "infoblox" {
  for_each    = local.ib_subnets
  name        = "${local.ib_name}-${each.key}"
  description = "sales.demos: Infoblox NIOS, ${each.key} card"
  vpc_id      = aws_vpc.demo.id
  tags        = { Name = "${local.ib_name}-${each.key}" }
}

resource "aws_vpc_security_group_egress_rule" "infoblox" {
  for_each          = local.ib_subnets
  security_group_id = aws_security_group.infoblox[each.key].id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

# The admin page and API, SSH, and DNS. DNS is not open to the internet either:
# an open DNS server gets used to attack others.
resource "aws_vpc_security_group_ingress_rule" "infoblox_admin" {
  for_each = var.infoblox_enabled ? {
    for rule in setproduct(["tcp 22", "tcp 443", "tcp 53", "udp 53"], var.infoblox_admin_cidrs) :
    join(" ", rule) => { protocol = split(" ", rule[0])[0], port = split(" ", rule[0])[1], from = rule[1] }
  } : {}

  security_group_id = aws_security_group.infoblox["lan1"].id
  description       = "Admin and DNS, from AAP and the presenter only"
  from_port         = tonumber(each.value.port)
  to_port           = tonumber(each.value.port)
  ip_protocol       = each.value.protocol
  cidr_ipv4         = each.value.from
}

resource "aws_vpc_security_group_ingress_rule" "infoblox_dns" {
  for_each = var.infoblox_enabled ? toset(["tcp", "udp"]) : []

  security_group_id = aws_security_group.infoblox["lan1"].id
  description       = "DNS, from the demo servers"
  from_port         = 53
  to_port           = 53
  ip_protocol       = each.value
  cidr_ipv4         = aws_subnet.demo.cidr_block
}

resource "aws_network_interface" "infoblox" {
  for_each        = local.ib_subnets
  subnet_id       = aws_subnet.infoblox[each.key].id
  private_ips     = [local.ib_ips[each.key]]
  security_groups = [aws_security_group.infoblox[each.key].id]
  tags            = { Name = "${local.ib_name}-${each.key}" }
}

resource "aws_eip" "infoblox" {
  count             = local.ib_count
  domain            = "vpc"
  network_interface = aws_network_interface.infoblox["lan1"].id
  tags              = { Name = "${local.ib_name}-lan1" }

  depends_on = [aws_internet_gateway.demo, aws_instance.infoblox]
}

# So a stop and start changes no address, as beside a BIG-IP (#1028).
resource "aws_eip" "infoblox_web" {
  count    = var.infoblox_enabled ? length(aws_instance.linux) : 0
  domain   = "vpc"
  instance = aws_instance.linux[count.index].id
  tags     = { Name = "${local.prefix}-web-${count.index + 1}" }

  depends_on = [aws_internet_gateway.demo]
}

resource "aws_key_pair" "infoblox" {
  count      = local.ib_count
  key_name   = local.ib_name
  public_key = var.demo_ssh_public_key
}

# Letters and digits only, so nothing in it can break the user data below.
resource "random_password" "infoblox" {
  count       = local.ib_count
  length      = 24
  special     = false
  min_lower   = 1
  min_upper   = 1
  min_numeric = 1
}

resource "aws_instance" "infoblox" {
  count = local.ib_count

  ami           = data.aws_ami.infoblox[0].id
  instance_type = var.infoblox_instance_type
  key_name      = aws_key_pair.infoblox[0].key_name

  dynamic "network_interface" {
    for_each = { mgmt = 0, lan1 = 1 }
    content {
      device_index         = network_interface.value
      network_interface_id = aws_network_interface.infoblox[network_interface.key].id
    }
  }

  user_data = <<-EOT
    #infoblox-config
    remote_console_enabled: y
    default_admin_password: ${local.ib_first_pass}
    temp_license: enterprise dns cloud nios ${var.infoblox_model}
  EOT

  # NOT "required", unlike every other server here. Infoblox's guide says to
  # allow both, and the appliance reads its license and password this way. It has
  # no AWS role, so there are no AWS keys to steal, only the replaced password.
  metadata_options {
    http_tokens = "optional"
  }

  # No size: the image sets it, 500 GB in 9.2.1. It is billed while stopped too.
  root_block_device {
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }

  tags        = { Name = local.ib_name }
  volume_tags = { Name = local.ib_name }

  # As for the web servers: a new image must not replace a running appliance.
  lifecycle {
    ignore_changes = [ami, user_data]

    precondition {
      condition     = !local.is_windows && !var.bigip_enabled && !var.firewall_enabled
      error_message = "infoblox_enabled needs os_type=linux, no BIG-IP and no firewall."
    }
    precondition {
      condition     = length(var.infoblox_admin_cidrs) > 0
      error_message = "infoblox_admin_cidrs must name AAP's address, or nothing can configure the appliance."
    }
  }

  depends_on = [aws_route_table_association.infoblox_lan1]
}
