variable "subscription_id" {
  description = "Azure Subscription ID"
  type        = string
}

variable "resource_group_name" {
  description = "Existing Azure Resource Group"
  type        = string
}

variable "location" {
  description = "Azure Region"
  type        = string
  default     = "centralindia"
}

variable "vm_name" {
  description = "Azure Virtual Machine Name"
  type        = string
  default     = "Ecosort-vm"
}

variable "vm_size" {
  description = "Azure Virtual Machine Size"
  type        = string
  default     = "Standard_B2ls_v2"
}

variable "admin_username" {
  description = "Ubuntu Administrator Username"
  type        = string
  default     = "azureuser"
}

variable "ssh_public_key_path" {
  description = "SSH Public Key File Path"
  type        = string
  default     = "/root/.ssh/ecosort_key.pub"
}

variable "allowed_ssh_cidr" {
  description = "Approved Public IP Address for SSH Access"
  type        = string

  validation {
    condition = (
      can(cidrhost(var.allowed_ssh_cidr, 0)) &&
      endswith(var.allowed_ssh_cidr, "/32")
    )

    error_message = "Enter an approved IPv4 address in /32 CIDR format."
  }
}
