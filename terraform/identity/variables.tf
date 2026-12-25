# The same names ../ocpvirt takes, because tasks/terraform_ocpvirt.yml and
# tasks/teardown_ocpvirt.yml pass the same -var list to both roots (#996).
# Terraform rejects a -var it has no declaration for, so every input those
# tasks pass is declared here, including the ones IdM pins.

variable "kubeconfig_path" {
  type    = string
  default = ""
}

variable "openshift_api_url" {
  type    = string
  default = ""
}

variable "openshift_api_token" {
  type      = string
  default   = ""
  sensitive = true
}

variable "openshift_insecure" {
  type    = bool
  default = true
}

variable "namespace" {
  description = "The identity namespace, sales-demos-identity-<env>. Separate from the demo VM namespace so cleaning that one never touches IdM or AD."
  type        = string

  validation {
    condition     = can(regex("^sales-demos-identity-[a-z0-9-]+$", var.namespace))
    error_message = "Identity servers live in their own namespace, sales-demos-identity-<env>, never the demo VM namespace (#996)."
  }
}

variable "vm_size_tier" {
  description = "Tier from ../ocpvirt/tiers.yaml. medium is enough: IdM with CA and DNS measured about 2.1 GiB in the #986 spike."
  type        = string
  default     = "medium"
}

variable "available_memory_gb" {
  type    = number
  default = 63
}

variable "linux_admin_username" {
  type    = string
  default = "cloud-user"
}

variable "linux_admin_password" {
  type      = string
  default   = ""
  sensitive = true
}

variable "demo_ssh_public_key" {
  type    = string
  default = ""
}

variable "secondary_network" {
  description = "The ClusterUserDefinedNetwork the IdM server, AD and enrolled guests share."
  type        = string

  validation {
    condition     = length(var.secondary_network) > 0
    error_message = "Identity servers need the secondary network: DNS and Kerberos are served on a fixed address there."
  }
}

variable "secondary_ips" {
  description = "Exactly one address in CIDR form, the server's fixed address on the secondary network."
  type        = list(string)

  validation {
    condition     = length(var.secondary_ips) == 1
    error_message = "One server, one address."
  }
}

# --- Pinned: declared only because the shared tasks pass them -------------

variable "os_type" {
  type    = string
  default = "linux"

  validation {
    condition     = var.os_type == (var.vm_role == "ad" ? "windows" : "linux")
    error_message = "The IdM server (vm_role=idm) is RHEL and the AD domain controller (vm_role=ad) is Windows."
  }
}

variable "vm_role" {
  type    = string
  default = "idm"

  validation {
    condition     = contains(["idm", "ad"], var.vm_role)
    error_message = "This root builds the identity servers only: vm_role must be idm or ad."
  }
}

variable "vm_count" {
  type    = number
  default = 1

  validation {
    condition     = var.vm_count == 1
    error_message = "One IdM server and one AD domain controller per environment. vm_count must be 1."
  }
}

variable "name_suffix" {
  type    = string
  default = ""

  validation {
    condition     = var.name_suffix == ""
    error_message = "Identity servers have fixed names; name_suffix must be empty."
  }
}

# The module is always given "" (see main.tf). This root uses it for the web
# UI proxy's Route; empty means no proxy (#998).
variable "openshift_apps_domain" {
  type    = string
  default = ""
}

# For the AD domain controller (vm_role=ad); IdM ignores both.
variable "windows_admin_username" {
  type    = string
  default = "demoadmin"
}

variable "windows_admin_password" {
  type      = string
  default   = ""
  sensitive = true
}

# Accepted and unused: the reencrypt web Route (#1018) is for demo web servers.
variable "web_tls_ca" {
  type    = string
  default = ""

  validation {
    condition     = var.web_tls_ca == ""
    error_message = "Identity servers get no demo web Route; web_tls_ca must be empty."
  }
}

variable "idm_domain" {
  description = "IdM DNS domain; the AAP host name is <vm>.<idm_domain>. Matches idm_domain in playbooks/group_vars/idmservers."
  type        = string
  default     = "idm.lab"
}

variable "ad_domain" {
  description = "AD forest DNS name; the AAP host name is <vm>.<ad_domain>. Matches ad_domain in playbooks/group_vars/adservers."
  type        = string
  default     = "ad.lab"
}

variable "idm_ui_proxy_image" {
  description = "Apache for the IdM web UI proxy (#998). Pinned by digest, the ubi9/httpd-24 build measured on #998; bump deliberately."
  type        = string
  default     = "registry.access.redhat.com/ubi9/httpd-24@sha256:7f5ae23919c77fc9e5f33fe5e7a23fa083b7e5108c66d29a34217c63b6f3a5b0"
}
