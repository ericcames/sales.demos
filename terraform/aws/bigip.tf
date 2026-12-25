# ---------------------------------------------------------------------------
# bigip.tf — an optional F5 BIG-IP in front of the web servers.
#
# ITS OWN SUBNET, so its two private addresses can be fixed without colliding
# with the web servers', and so turning it on never moves them to another zone.
#
# ONE NETWORK CARD, TWO ADDRESSES. BIG-IP serves its admin page on 8443 of the
# first. The virtual server listens on the second. Each has its own Elastic IP,
# and so does each web server, so a stop and start changes no address (#1028).
# Both share one security group, so 80 and 443 open only once the admin page has
# left 443: see bigip_admin_moved below.
#
# NO PASSWORD HERE. AWS gives the admin user our SSH key, and the playbooks set
# the password over SSH, so it never reaches the plan or the state.
# ---------------------------------------------------------------------------

locals {
  bigip_count      = var.bigip_enabled ? 1 : 0
  bigip_name       = "${local.prefix}-bigip"
  bigip_cidr       = "10.99.2.0/24"
  bigip_private_ip = cidrhost(local.bigip_cidr, 10)
  bigip_vip        = cidrhost(local.bigip_cidr, 20)
}

data "aws_ami" "bigip" {
  count       = local.bigip_count
  most_recent = true
  owners      = ["aws-marketplace"]

  filter {
    name   = "name"
    values = [var.bigip_image]
  }
}

data "aws_ec2_instance_type_offerings" "bigip" {
  count         = local.bigip_count
  location_type = "availability-zone"

  filter {
    name   = "instance-type"
    values = [var.bigip_instance_type]
  }
}

resource "aws_subnet" "bigip" {
  count                   = local.bigip_count
  vpc_id                  = aws_vpc.demo.id
  cidr_block              = local.bigip_cidr
  availability_zone       = sort(data.aws_ec2_instance_type_offerings.bigip[0].locations)[0]
  map_public_ip_on_launch = true
  tags                    = { Name = local.bigip_name }
}

resource "aws_route_table_association" "bigip" {
  count          = local.bigip_count
  subnet_id      = aws_subnet.bigip[0].id
  route_table_id = aws_route_table.demo.id
}

resource "aws_key_pair" "bigip" {
  count      = local.bigip_count
  key_name   = local.bigip_name
  public_key = var.demo_ssh_public_key
}

resource "aws_security_group" "bigip" {
  count       = local.bigip_count
  name        = local.bigip_name
  description = "sales.demos: BIG-IP admin from named addresses, web from anywhere"
  vpc_id      = aws_vpc.demo.id
  tags        = { Name = local.bigip_name }
}

resource "aws_vpc_security_group_egress_rule" "bigip" {
  count             = local.bigip_count
  security_group_id = aws_security_group.bigip[0].id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

# Admin page and API, and SSH: AAP and the presenter only.
resource "aws_vpc_security_group_ingress_rule" "bigip_admin" {
  for_each = var.bigip_enabled ? {
    for pair in setproduct([22, 8443], var.bigip_admin_cidrs) : "${pair[0]} ${pair[1]}" => pair
  } : {}

  security_group_id = aws_security_group.bigip[0].id
  description       = "BIG-IP admin, from AAP and the presenter only"
  from_port         = each.value[0]
  to_port           = each.value[0]
  ip_protocol       = "tcp"
  cidr_ipv4         = each.value[1]
}

# A BOOTING BIG-IP SERVES ITS ADMIN LOGIN PAGE ON 443, for about a minute, and
# only then moves it to 8443 (measured 2026-12-23, #956). So 80 and 443 open to
# the internet after 8443 answers, not before.
resource "terraform_data" "bigip_admin_moved" {
  count            = local.bigip_count
  triggers_replace = aws_instance.bigip[0].id

  provisioner "local-exec" {
    command = <<-EOT
      for i in $(seq 90); do
        curl -sk -m 5 -o /dev/null "https://${aws_eip.bigip_admin[0].public_ip}:8443/" && exit 0
        sleep 5
      done
      echo "The BIG-IP admin page never answered on 8443, so its web ports stay closed." >&2
      exit 1
    EOT
  }

  depends_on = [
    aws_vpc_security_group_ingress_rule.bigip_admin,
    aws_vpc_security_group_egress_rule.bigip,
  ]
}

resource "aws_vpc_security_group_ingress_rule" "bigip_web" {
  for_each = var.bigip_enabled ? toset(["80", "443"]) : []

  security_group_id = aws_security_group.bigip[0].id
  description       = "The load-balanced web page"
  from_port         = tonumber(each.value)
  to_port           = tonumber(each.value)
  ip_protocol       = "tcp"
  cidr_ipv4         = "0.0.0.0/0"

  depends_on = [terraform_data.bigip_admin_moved]
}

resource "aws_instance" "bigip" {
  count = local.bigip_count

  ami                    = data.aws_ami.bigip[0].id
  instance_type          = var.bigip_instance_type
  key_name               = aws_key_pair.bigip[0].key_name
  subnet_id              = aws_subnet.bigip[0].id
  private_ip             = local.bigip_private_ip
  secondary_private_ips  = [local.bigip_vip]
  vpc_security_group_ids = [aws_security_group.bigip[0].id]

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }

  tags        = { Name = local.bigip_name }
  volume_tags = { Name = local.bigip_name }

  # As for the web servers: a new F5 image must not replace a running BIG-IP.
  lifecycle {
    ignore_changes = [ami]

    precondition {
      condition     = !local.is_windows
      error_message = "bigip_enabled needs os_type=linux."
    }
    precondition {
      condition     = length(var.bigip_admin_cidrs) > 0
      error_message = "bigip_admin_cidrs must name AAP's address, or nothing can configure the BIG-IP."
    }
  }

  depends_on = [aws_route_table_association.bigip]
}

# AWS gives a server a new public address each time it is stopped and started,
# unless it has a fixed one. AAP's hosts and the pool members go by these names.
# The BIG-IP still gets an ordinary public address at launch, so it can reach
# F5's license server while it boots; this one replaces it seconds later.
resource "aws_eip" "bigip_admin" {
  count                     = local.bigip_count
  domain                    = "vpc"
  instance                  = aws_instance.bigip[0].id
  associate_with_private_ip = local.bigip_private_ip
  tags                      = { Name = "${local.bigip_name}-admin" }

  depends_on = [aws_internet_gateway.demo]
}

resource "aws_eip" "bigip_web" {
  count    = var.bigip_enabled ? var.vm_count : 0
  domain   = "vpc"
  instance = aws_instance.linux[count.index].id
  tags     = { Name = "${local.prefix}-web-${count.index + 1}" }

  depends_on = [aws_internet_gateway.demo]
}

resource "aws_eip" "bigip" {
  count                     = local.bigip_count
  domain                    = "vpc"
  instance                  = aws_instance.bigip[0].id
  associate_with_private_ip = local.bigip_vip
  tags                      = { Name = "${local.bigip_name}-vip" }

  depends_on = [aws_internet_gateway.demo]
}
