output "vnet_id" {
  description = "ID of the platform VNet."
  value       = azurerm_virtual_network.this.id
}

output "aks_nodes_subnet_id" {
  description = "ID of the AKS node subnet."
  value       = azurerm_subnet.aks_nodes.id
}
