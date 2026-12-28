# ---------------------------------------------------------------------------
# The shared names (vm_size_tier, os_type, vm_role, vm_count, name_suffix) are
# the contract with the AAP survey and terraform/ocpvirt. Keep them identical.
# ---------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region. Defaults come from inventory/group_vars/aap/aws.yml."
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "sales.demos environment name (sandbox, demo). Tagged on every resource and part of the AAP host name."
  type        = string
}

variable "vm_size_tier" {
  description = "T-shirt size from the AAP survey. Mapped to an EC2 instance type in tiers.yaml."
  type        = string
  default     = "small"

  validation {
    condition     = contains(["small", "medium", "large"], var.vm_size_tier)
    error_message = "vm_size_tier must be one of: small, medium, large."
  }
}

variable "os_type" {
  description = "linux or windows. One state holds one OS."
  type        = string
  default     = "linux"

  validation {
    condition     = contains(["linux", "windows"], var.os_type)
    error_message = "os_type must be linux or windows."
  }
}

variable "vm_role" {
  description = "Workload role. Part of the VM name and of the Terraform state key."
  type        = string
  default     = "web"

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{0,7}$", var.vm_role))
    error_message = "vm_role must be 1-8 characters, lowercase alphanumeric, starting with a letter."
  }
}

variable "vm_count" {
  description = "Number of VMs to create for this role."
  type        = number
  default     = 1

  validation {
    condition     = var.vm_count >= 1 && var.vm_count <= 2 && floor(var.vm_count) == var.vm_count
    error_message = "vm_count must be 1 or 2."
  }
}

variable "name_suffix" {
  description = "Short suffix appended to VM names. Empty for deterministic names."
  type        = string
  default     = ""

  validation {
    condition     = can(regex("^[a-z0-9]*$", var.name_suffix))
    error_message = "name_suffix must be lowercase alphanumeric only."
  }
}

variable "linux_admin_username" {
  description = "Login user created by cloud-init. cloud-user, not the image's ec2-user, so AAP's one Linux Machine credential works on both providers."
  type        = string
  default     = "cloud-user"
}

variable "demo_ssh_public_key" {
  description = "SSH public key for the login user. The only way in: password SSH is off."
  type        = string

  validation {
    condition     = can(regex("^(ssh-|ecdsa-)", var.demo_ssh_public_key))
    error_message = "demo_ssh_public_key must be an SSH public key. Without it nothing can log in to the guest."
  }
}

variable "ssh_allowed_cidrs" {
  description = "Source ranges allowed to reach port 22. Open by default because AAP's and the presenter's addresses are not known in advance; login is key-only."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "windows_admin_username" {
  description = "Local administrator AAP logs in as. Matches the Sales Demos - Windows Machine credential."
  type        = string
  default     = "demoadmin"
}

variable "windows_admin_password" {
  description = "Its password. Reaches the guest through EC2 user data."
  type        = string
  default     = ""
  sensitive   = true
}

variable "winrm_allowed_cidrs" {
  description = "Source ranges allowed to reach WinRM: the address AAP connects from. terraform_aws.yml looks it up."
  type        = list(string)
  default     = []
}

variable "rdp_allowed_cidrs" {
  description = "Source ranges allowed to reach Remote Desktop. Empty keeps it closed."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.rdp_allowed_cidrs : endswith(c, "/32")])
    error_message = "rdp_allowed_cidrs takes single addresses (/32) only."
  }
}

variable "bigip_enabled" {
  description = "Build an F5 BIG-IP beside the web servers. Linux only."
  type        = bool
  default     = false
}

variable "bigip_image" {
  description = "Marketplace image name pattern. Sets the version, edition and speed. The AWS account must have accepted the terms of that exact product."
  type        = string
  default     = "F5 BIGIP-17.5.1*PAYG-Good 1Gbps*"
}

variable "bigip_instance_type" {
  description = "EC2 type for the BIG-IP. F5 does not support t3 for this image."
  type        = string
  default     = "m5.xlarge"
}

variable "bigip_admin_cidrs" {
  description = "Addresses allowed to reach the BIG-IP admin page and SSH: AAP, and the presenter. terraform_aws.yml looks them up."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.bigip_admin_cidrs : endswith(c, "/32")])
    error_message = "bigip_admin_cidrs takes single addresses (/32) only."
  }
}

variable "firewall_enabled" {
  description = "Build a Palo Alto firewall in front of the web server. Linux only, one server."
  type        = bool
  default     = false
}

variable "firewall_image" {
  description = "Marketplace image name pattern. The ID at the end is VM-Series Bundle 1, billed by the hour. The AWS account must have accepted the terms of that exact product."
  type        = string
  default     = "PA-VM-AWS-11.2*-0825b781-215f-4686-8da2-b95275cc8dd0"
}

variable "firewall_instance_type" {
  description = "EC2 type for the firewall. It needs three network cards or more."
  type        = string
  default     = "m5.xlarge"
}

variable "firewall_admin_cidrs" {
  description = "Addresses allowed to log in to the firewall, and to the web server through it: AAP, and the presenter. terraform_aws.yml looks them up."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.firewall_admin_cidrs : endswith(c, "/32")])
    error_message = "firewall_admin_cidrs takes single addresses (/32) only."
  }
}

variable "infoblox_enabled" {
  description = "Build an Infoblox NIOS appliance beside the web servers. Linux only."
  type        = bool
  default     = false
}

variable "infoblox_image" {
  description = "Marketplace image name pattern. The ID at the end is the bring-your-own-license product, which can start on a temporary license; the pay-as-you-go one cannot. The AWS account must have accepted the terms of that exact product."
  type        = string
  default     = "Infoblox NIOS-9.2*-3d6f2259-6756-484c-ac5e-f2d9330afe95"
}

variable "infoblox_instance_type" {
  description = "EC2 type for the appliance. It must suit infoblox_model."
  type        = string
  default     = "m6i.2xlarge"
}

variable "infoblox_model" {
  description = "Appliance model named in the temporary license. Infoblox pairs IB-V926 with m6i.2xlarge."
  type        = string
  default     = "IB-V926"

  validation {
    condition     = can(regex("^IB-V[0-9]+$", var.infoblox_model))
    error_message = "infoblox_model must look like IB-V926."
  }
}

variable "infoblox_admin_cidrs" {
  description = "Addresses allowed to reach the appliance's admin page, API, SSH and DNS: AAP, and the presenter."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.infoblox_admin_cidrs : endswith(c, "/32")])
    error_message = "infoblox_admin_cidrs takes single addresses (/32) only."
  }
}
