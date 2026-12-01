locals {
  name_suffix = "${var.project}-${var.environment}"

  tags = merge(
    {
      project     = "aks-gitops-platform"
      environment = var.environment
      managed-by  = "terraform"
    },
    var.tags,
  )
}

# Single resource group for the lab so a session can be torn down cleanly.
resource "azurerm_resource_group" "platform" {
  name     = "rg-${local.name_suffix}"
  location = var.location
  tags     = local.tags
}

module "network" {
  source = "../../modules/network"

  name_suffix         = local.name_suffix
  resource_group_name = azurerm_resource_group.platform.name
  location            = azurerm_resource_group.platform.location
  hub_address_space   = var.hub_address_space
  spoke_address_space = var.spoke_address_space

  hub_subnets = {
    jumpbox = cidrsubnet(var.hub_address_space, 11, 8) # 10.0.1.0/27
  }

  spoke_subnets = {
    aks_nodes         = cidrsubnet(var.spoke_address_space, 6, 0)   # 10.1.0.0/22
    private_endpoints = cidrsubnet(var.spoke_address_space, 11, 32) # 10.1.4.0/27
  }

  tags = local.tags
}

# Remaining modules are wired in phase by phase:
#   Phase 2: module "aks", module "acr", module "keyvault"
#   Phase 4: module "monitoring"
