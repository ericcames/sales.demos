variable "azure_resource_group" {
  description = "The resource group RHDP created with the environment."
  type        = string
}

variable "environment" {
  description = "sales.demos environment name."
  type        = string
}

variable "lab_vm_size" {
  description = "Must support nested virtualization. Upstream uses Standard_D32s_v3; the four routers need far less."
  type        = string
  default     = "Standard_D8s_v5"
}

variable "node_vm_size" {
  description = "The execution node only runs Ansible jobs."
  type        = string
  default     = "Standard_D2s_v5"
}

variable "demo_ssh_public_key" {
  description = "SSH public key for cloud-user on both VMs."
  type        = string
}

variable "aap_cidr" {
  description = "The one address AAP connects from. No default, so nobody opens this by accident."
  type        = string

  validation {
    condition     = can(cidrhost(var.aap_cidr, 0)) && endswith(var.aap_cidr, "/32")
    error_message = "aap_cidr takes one IPv4 address, written as a /32."
  }
}

variable "laptop_cidr" {
  description = "The one address the presenter connects from. No default either."
  type        = string

  validation {
    condition     = can(cidrhost(var.laptop_cidr, 0)) && endswith(var.laptop_cidr, "/32")
    error_message = "laptop_cidr takes one IPv4 address, written as a /32."
  }
}
