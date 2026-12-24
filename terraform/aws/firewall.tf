# ---------------------------------------------------------------------------
# firewall.tf — an optional Palo Alto VM-Series in front of the web server (#979).
#
#   internet -> outside card -> firewall -> inside card -> web server
#
# THE WEB SERVER HAS NO PUBLIC ADDRESS when this is on. Everything to and from
# it crosses the firewall, including AAP's SSH, so nothing reaches it until the
# firewall is configured. A new VM-Series passes no traffic.
#
# THREE NETWORK CARDS, IN THIS ORDER: PAN-OS takes the first as management, the
# second as ethernet1/1 (outside) and the third as ethernet1/2 (inside).
#
# THE DEMO PORTS ARE OPEN TO THE INTERNET HERE, on purpose: the firewall is what
# allows or blocks them. If AWS blocked them, the demo would prove nothing. The
# admin page and SSH are open to AAP and the presenter only.
#
# NO PASSWORD HERE. AWS gives the admin user our SSH key, and the playbooks set
# the password over SSH, so it never reaches the plan or the state.
# ---------------------------------------------------------------------------

locals {
  fw_count      = var.firewall_enabled ? 1 : 0
  fw_name       = "${local.prefix}-firewall"
  fw_cidrs      = { mgmt = "10.99.3.0/24", outside = "10.99.4.0/24", inside = "10.99.5.0/24" }
  fw_subnets    = var.firewall_enabled ? local.fw_cidrs : {}
  fw_ips        = { for name, cidr in local.fw_cidrs : name => cidrhost(cidr, 10) }
  fw_server_ip  = cidrhost(local.fw_cidrs.inside, 20)
  fw_demo_ports = ["80", "443", "8080"]
}

data "aws_ami" "firewall" {
  count       = local.fw_count
  most_recent = true
  owners      = ["aws-marketplace"]

  filter {
    name   = "name"
    values = [var.firewall_image]
  }
}

data "aws_ec2_instance_type_offerings" "firewall" {
  count         = local.fw_count
  location_type = "availability-zone"

  filter {
    name   = "instance-type"
    values = [var.firewall_instance_type]
  }
}

# One zone for all three, because a server's cards must share its zone. It has to
# sell both the firewall's type and the web server's.
resource "aws_subnet" "firewall" {
  for_each   = local.fw_subnets
  vpc_id     = aws_vpc.demo.id
  cidr_block = each.value
  availability_zone = sort(setintersection(
    data.aws_ec2_instance_type_offerings.firewall[0].locations,
    data.aws_ec2_instance_type_offerings.zones.locations,
  ))[0]
  tags = { Name = "${local.fw_name}-${each.key}" }
}

resource "aws_route_table_association" "firewall_public" {
  for_each       = var.firewall_enabled ? toset(["mgmt", "outside"]) : []
  subnet_id      = aws_subnet.firewall[each.key].id
  route_table_id = aws_route_table.demo.id
}

# The web server's way out is the firewall, not the internet gateway.
resource "aws_route_table" "firewall_inside" {
  count  = local.fw_count
  vpc_id = aws_vpc.demo.id
  tags   = { Name = "${local.fw_name}-inside" }

  route {
    cidr_block           = "0.0.0.0/0"
    network_interface_id = aws_network_interface.firewall["inside"].id
  }
}

resource "aws_route_table_association" "firewall_inside" {
  count          = local.fw_count
  subnet_id      = aws_subnet.firewall["inside"].id
  route_table_id = aws_route_table.firewall_inside[0].id
}

resource "aws_security_group" "firewall" {
  for_each    = local.fw_subnets
  name        = "${local.fw_name}-${each.key}"
  description = "sales.demos: Palo Alto firewall, ${each.key} card"
  vpc_id      = aws_vpc.demo.id
  tags        = { Name = "${local.fw_name}-${each.key}" }
}

resource "aws_vpc_security_group_egress_rule" "firewall" {
  for_each          = local.fw_subnets
  security_group_id = aws_security_group.firewall[each.key].id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

# Logins: the firewall's own admin page and SSH, and SSH to the web server
# through the outside card.
resource "aws_vpc_security_group_ingress_rule" "firewall_admin" {
  for_each = var.firewall_enabled ? {
    for rule in setproduct(["mgmt 22", "mgmt 443", "outside 22"], var.firewall_admin_cidrs) :
    join(" ", rule) => { card = split(" ", rule[0])[0], port = split(" ", rule[0])[1], from = rule[1] }
  } : {}

  security_group_id = aws_security_group.firewall[each.value.card].id
  description       = "Logins, from AAP and the presenter only"
  from_port         = tonumber(each.value.port)
  to_port           = tonumber(each.value.port)
  ip_protocol       = "tcp"
  cidr_ipv4         = each.value.from
}

resource "aws_vpc_security_group_ingress_rule" "firewall_demo" {
  for_each = var.firewall_enabled ? toset(local.fw_demo_ports) : []

  security_group_id = aws_security_group.firewall["outside"].id
  description       = "Demo port. The firewall decides"
  from_port         = tonumber(each.value)
  to_port           = tonumber(each.value)
  ip_protocol       = "tcp"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_ingress_rule" "firewall_inside" {
  count             = local.fw_count
  security_group_id = aws_security_group.firewall["inside"].id
  description       = "Anything the web server sends"
  ip_protocol       = "-1"
  cidr_ipv4         = local.fw_cidrs.inside
}

# AWS drops traffic a server forwards for others unless source_dest_check is off.
resource "aws_network_interface" "firewall" {
  for_each          = local.fw_subnets
  subnet_id         = aws_subnet.firewall[each.key].id
  private_ips       = [local.fw_ips[each.key]]
  security_groups   = [aws_security_group.firewall[each.key].id]
  source_dest_check = each.key == "mgmt"
  tags              = { Name = "${local.fw_name}-${each.key}" }
}

resource "aws_eip" "firewall" {
  for_each          = var.firewall_enabled ? toset(["mgmt", "outside"]) : []
  domain            = "vpc"
  network_interface = aws_network_interface.firewall[each.key].id
  tags              = { Name = "${local.fw_name}-${each.key}" }

  depends_on = [aws_internet_gateway.demo, aws_instance.firewall]
}

resource "aws_key_pair" "firewall" {
  count      = local.fw_count
  key_name   = local.fw_name
  public_key = var.demo_ssh_public_key
}

resource "aws_instance" "firewall" {
  count = local.fw_count

  ami           = data.aws_ami.firewall[0].id
  instance_type = var.firewall_instance_type
  key_name      = aws_key_pair.firewall[0].key_name

  dynamic "network_interface" {
    for_each = { mgmt = 0, outside = 1, inside = 2 }
    content {
      device_index         = network_interface.value
      network_interface_id = aws_network_interface.firewall[network_interface.key].id
    }
  }

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }

  tags        = { Name = local.fw_name }
  volume_tags = { Name = local.fw_name }

  # As for the web servers: a new image must not replace a running firewall.
  lifecycle {
    ignore_changes = [ami]

    precondition {
      condition     = !local.is_windows && var.vm_count == 1 && !var.bigip_enabled
      error_message = "firewall_enabled needs os_type=linux, vm_count=1 and no BIG-IP."
    }
    precondition {
      condition     = length(var.firewall_admin_cidrs) > 0
      error_message = "firewall_admin_cidrs must name AAP's address, or nothing can configure the firewall."
    }
  }
}
