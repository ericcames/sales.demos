# ---------------------------------------------------------------------------
# bigip.tf — an optional F5 BIG-IP in front of the web servers.
#
# ITS OWN SUBNET, so its two private addresses can be fixed without colliding
# with the web servers', and so turning it on never moves them to another zone.
#
# ONE NETWORK CARD, TWO ADDRESSES. BIG-IP serves its admin page on 8443 of the
# first. The virtual server listens on the second, which has the Elastic IP.
# Both share one security group, so 80 and 443 are open on the first as well;
# nothing listens there once BIG-IP has moved its admin page to 8443.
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

  ingress {
    description = "Admin page and API, from AAP and the presenter only"
    from_port   = 8443
    to_port     = 8443
    protocol    = "tcp"
    cidr_blocks = var.bigip_admin_cidrs
  }

  ingress {
    description = "SSH, from AAP and the presenter only"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = var.bigip_admin_cidrs
  }

  dynamic "ingress" {
    for_each = [80, 443]
    content {
      description = "The load-balanced web page"
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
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

resource "aws_eip" "bigip" {
  count                     = local.bigip_count
  domain                    = "vpc"
  instance                  = aws_instance.bigip[0].id
  associate_with_private_ip = local.bigip_vip
  tags                      = { Name = "${local.bigip_name}-vip" }

  depends_on = [aws_internet_gateway.demo]
}
