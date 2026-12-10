# ---------------------------------------------------------------------------
# One VNet for the platform. With Azure CNI Overlay, pods get IPs from a
# private overlay range (see modules/aks), so only nodes consume VNet
# addresses and the node subnet can stay small.
# ---------------------------------------------------------------------------
resource "azurerm_virtual_network" "this" {
  name                = "vnet-${var.name_suffix}"
  resource_group_name = var.resource_group_name
  location            = var.location
  address_space       = [var.address_space]
  tags                = var.tags
}

resource "azurerm_subnet" "aks_nodes" {
  name                 = "snet-aks-nodes"
  resource_group_name  = var.resource_group_name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [var.aks_nodes_subnet_prefix]

  # Traffic from the nodes to Key Vault leaves the VNet tagged with this
  # subnet's identity, so the vault firewall can admit "this subnet" instead
  # of the cluster's outbound public IP (which changes every session).
  # Phase 5 replaces this with a private endpoint.
  service_endpoints = ["Microsoft.KeyVault"]
}

# Subnet-level NSG. The default rules already allow VNet and load balancer
# traffic and deny inbound from the internet, which is what we want: nothing
# is exposed publicly yet. AKS adds its own NSG on the node NICs for any
# LoadBalancer services it creates.
resource "azurerm_network_security_group" "aks_nodes" {
  name                = "nsg-aks-nodes-${var.name_suffix}"
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags
}

resource "azurerm_subnet_network_security_group_association" "aks_nodes" {
  subnet_id                 = azurerm_subnet.aks_nodes.id
  network_security_group_id = azurerm_network_security_group.aks_nodes.id
}
