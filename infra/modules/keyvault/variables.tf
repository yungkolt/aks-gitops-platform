variable "name" {
  description = "Vault name. Globally unique, 3-24 characters, letters, digits and hyphens."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9-]{1,22}[a-zA-Z0-9]$", var.name))
    error_message = "Key Vault names are 3-24 characters, start with a letter and end with a letter or digit."
  }
}

variable "resource_group_name" {
  description = "Resource group for the vault."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "tenant_id" {
  description = "Entra tenant that authenticates requests to the vault."
  type        = string
}

variable "allowed_ip_ranges" {
  description = "Public CIDRs allowed through the vault firewall (the operator's)."
  type        = list(string)
  default     = []
}

variable "allowed_subnet_ids" {
  description = "Subnets allowed through the vault firewall. Each needs the Microsoft.KeyVault service endpoint."
  type        = list(string)
  default     = []
}

variable "secrets_officer_object_ids" {
  description = "Entra object IDs granted Key Vault Secrets Officer (manage secret values)."
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default     = {}
}
