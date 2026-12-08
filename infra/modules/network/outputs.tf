output "hub_vnet_id" {
  description = "ID of the hub VNet."
  value       = azurerm_virtual_network.this["hub"].id
}

output "spoke_vnet_id" {
  description = "ID of the spoke VNet."
  value       = azurerm_virtual_network.this["spoke"].id
}

output "subnet_ids" {
  description = "Subnet IDs keyed \"<vnet>-<subnet>\", for example spoke-aks_nodes."
  value       = { for k, s in azurerm_subnet.this : k => s.id }
}

output "private_dns_zone_ids" {
  description = "Private DNS zone IDs keyed by the names in var.private_dns_zones."
  value       = { for k, z in azurerm_private_dns_zone.this : k => z.id }
}
