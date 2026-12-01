# ---------------------------------------------------------------------------
# Hub-spoke network.
#
#   hub   - shared services: the jump VM (Tailscale subnet router) today,
#           room for Azure Firewall or a VPN gateway later.
#   spoke - the workload: AKS nodes and private endpoints.
#
# The VNets are peered both ways. Private DNS zones are linked to both, so a
# name like kv-x.vault.azure.net resolves to its private endpoint from the
# cluster and from the jump VM alike.
# ---------------------------------------------------------------------------
locals {
  vnets = {
    hub = {
      address_space = var.hub_address_space
      subnets       = var.hub_subnets
    }
    spoke = {
      address_space = var.spoke_address_space
      subnets       = var.spoke_subnets
    }
  }

  # Flatten to one map keyed "<vnet>-<subnet>" so subnets and NSGs can be
  # created with a single for_each each.
  subnets = merge([
    for vnet_key, vnet in local.vnets : {
      for subnet_key, cidr in vnet.subnets : "${vnet_key}-${subnet_key}" => {
        vnet = vnet_key
        name = subnet_key
        cidr = cidr
      }
    }
  ]...)

  # Subnets that are allowed to reach private endpoints on 443.
  private_endpoint_clients = [
    var.spoke_subnets["aks_nodes"],
    lookup(var.hub_subnets, "jumpbox", null),
  ]
}

resource "azurerm_virtual_network" "this" {
  for_each = local.vnets

  name                = "vnet-${each.key}-${var.name_suffix}"
  resource_group_name = var.resource_group_name
  location            = var.location
  address_space       = [each.value.address_space]
  tags                = var.tags
}

resource "azurerm_subnet" "this" {
  for_each = local.subnets

  name                 = "snet-${replace(each.value.name, "_", "-")}"
  resource_group_name  = var.resource_group_name
  virtual_network_name = azurerm_virtual_network.this[each.value.vnet].name
  address_prefixes     = [each.value.cidr]

  # Apply NSG rules to private endpoints too; by default they bypass them.
  private_endpoint_network_policies = each.key == "spoke-private_endpoints" ? "Enabled" : "Disabled"

  # Nothing here should rely on implicit outbound access, which Azure is
  # retiring. AKS brings its own load balancer for egress; the jump VM gets
  # a public IP only for Tailscale's outbound coordination traffic.
  default_outbound_access_enabled = false
}

# --- peering ---------------------------------------------------------------

resource "azurerm_virtual_network_peering" "hub_to_spoke" {
  name                      = "peer-hub-to-spoke"
  resource_group_name       = var.resource_group_name
  virtual_network_name      = azurerm_virtual_network.this["hub"].name
  remote_virtual_network_id = azurerm_virtual_network.this["spoke"].id

  allow_virtual_network_access = true
  allow_forwarded_traffic      = false
}

resource "azurerm_virtual_network_peering" "spoke_to_hub" {
  name                      = "peer-spoke-to-hub"
  resource_group_name       = var.resource_group_name
  virtual_network_name      = azurerm_virtual_network.this["spoke"].name
  remote_virtual_network_id = azurerm_virtual_network.this["hub"].id

  allow_virtual_network_access = true
  # The Tailscale subnet router SNATs tailnet traffic to the jump VM's own
  # address, so nothing crossing the peering is forwarded. Revisit when a
  # firewall in the hub starts routing spoke egress.
  allow_forwarded_traffic = false
}

# --- private DNS -----------------------------------------------------------

resource "azurerm_private_dns_zone" "this" {
  for_each = var.private_dns_zones

  name                = each.value
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "this" {
  for_each = {
    for pair in setproduct(keys(var.private_dns_zones), keys(local.vnets)) :
    "${pair[0]}-${pair[1]}" => { zone = pair[0], vnet = pair[1] }
  }

  name                  = "link-${each.value.vnet}"
  resource_group_name   = var.resource_group_name
  private_dns_zone_name = azurerm_private_dns_zone.this[each.value.zone].name
  virtual_network_id    = azurerm_virtual_network.this[each.value.vnet].id
  registration_enabled  = false
  tags                  = var.tags
}
