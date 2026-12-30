variable "azure_resource_group" {
  description = "The resource group RHDP created with the environment."
  type        = string
}

variable "environment" {
  description = "sales.demos environment name."
  type        = string
}

variable "vm_size" {
  description = "Must support nested virtualization. Upstream uses Standard_D32s_v3; the four routers need far less."
  type        = string
  default     = "Standard_D8s_v5"
}

variable "demo_ssh_public_key" {
  description = "SSH public key for cloud-user on the host."
  type        = string
}

variable "allowed_cidrs" {
  description = "The only addresses that may connect: AAP's and the presenter's. No default, so nobody opens this by accident."
  type        = list(string)

  validation {
    condition     = length(var.allowed_cidrs) > 0 && alltrue([for c in var.allowed_cidrs : endswith(c, "/32")])
    error_message = "allowed_cidrs takes single addresses (/32) only, and at least one."
  }
}
