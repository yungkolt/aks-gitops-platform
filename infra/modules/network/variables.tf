variable "name_suffix" {
  description = "Suffix appended to every resource name, for example aksplat-dev."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group the network is created in."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "hub_address_space" {
  description = "Address space of the hub VNet."
  type        = string
  default     = "10.0.0.0/16"
}

variable "spoke_address_space" {
  description = "Address space of the spoke VNet."
  type        = string
  default     = "10.1.0.0/16"
}

variable "hub_subnets" {
  description = "Hub subnets by key. Each gets its own NSG."
  type        = map(string)

  default = {
    jumpbox = "10.0.1.0/27"
  }
}

variable "spoke_subnets" {
  # With Azure CNI Overlay, pods take IPs from a private overlay range, not
  # the VNet, so the node subnet only needs one address per node.
  description = "Spoke subnets by key. Each gets its own NSG. Keys aks_nodes and private_endpoints are required."
  type        = map(string)

  default = {
    aks_nodes         = "10.1.0.0/22"
    private_endpoints = "10.1.4.0/27"
  }

  validation {
    condition     = alltrue([for k in ["aks_nodes", "private_endpoints"] : contains(keys(var.spoke_subnets), k)])
    error_message = "spoke_subnets must define aks_nodes and private_endpoints."
  }
}

variable "private_dns_zones" {
  description = "Private DNS zones created once and linked to both VNets, keyed by a short name."
  type        = map(string)

  default = {
    keyvault = "privatelink.vaultcore.azure.net"
  }
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default     = {}
}
