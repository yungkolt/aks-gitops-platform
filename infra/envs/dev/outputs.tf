output "resource_group_name" {
  description = "Resource group holding the dev platform."
  value       = azurerm_resource_group.platform.name
}

output "subnet_ids" {
  description = "Subnet IDs from the network module, keyed \"<vnet>-<subnet>\"."
  value       = module.network.subnet_ids
}
