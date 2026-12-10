data "azurerm_client_config" "current" {}

locals {
  name_suffix = "${var.project}-${var.environment}"

  # Key Vault names are global. A suffix derived from the subscription keeps
  # the name the same every session, which is what lets a destroyed vault be
  # recovered on the next apply (see modules/keyvault).
  global_suffix = substr(sha1(data.azurerm_client_config.current.subscription_id), 0, 6)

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

# --- Phase 1: network and cluster ------------------------------------------

module "network" {
  source = "../../modules/network"

  name_suffix         = local.name_suffix
  resource_group_name = azurerm_resource_group.platform.name
  location            = azurerm_resource_group.platform.location
  tags                = local.tags
}

module "aks" {
  source = "../../modules/aks"

  name_suffix         = local.name_suffix
  resource_group_name = azurerm_resource_group.platform.name
  location            = azurerm_resource_group.platform.location
  tenant_id           = data.azurerm_client_config.current.tenant_id
  nodes_subnet_id     = module.network.aks_nodes_subnet_id
  kubernetes_version  = var.kubernetes_version
  node_vm_size        = var.node_vm_size

  api_server_authorized_ip_ranges = var.api_server_authorized_ip_ranges
  cluster_admin_object_ids        = var.cluster_admin_object_ids

  tags = local.tags
}

# --- Phase 2: GitOps and secrets ------------------------------------------

module "flux" {
  source = "../../modules/flux"

  cluster_id = module.aks.cluster_id
  git_url    = var.gitops_repo_url
  git_branch = var.gitops_branch
}

module "keyvault" {
  source = "../../modules/keyvault"

  name                = "kv-${local.name_suffix}-${local.global_suffix}"
  resource_group_name = azurerm_resource_group.platform.name
  location            = azurerm_resource_group.platform.location
  tenant_id           = data.azurerm_client_config.current.tenant_id

  allowed_ip_ranges          = var.api_server_authorized_ip_ranges
  allowed_subnet_ids         = [module.network.aks_nodes_subnet_id]
  secrets_officer_object_ids = var.cluster_admin_object_ids

  tags = local.tags
}

# Wired in later phases:
#   Phase 3: module "acr", app workload identity
#   Phase 4: module "monitoring"
