variable "name_suffix" {
  description = "Suffix for resource names, e.g. aksplat-dev."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group for the network resources."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "address_space" {
  description = "VNet address space."
  type        = string
  default     = "10.10.0.0/16"
}

variable "aks_nodes_subnet_prefix" {
  description = "Node subnet. A /24 holds ~250 nodes, far more than a lab needs."
  type        = string
  default     = "10.10.0.0/24"
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default     = {}
}
