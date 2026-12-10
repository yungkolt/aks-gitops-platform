output "configuration_name" {
  description = "Name of the Flux configuration (az k8s-configuration flux show -n ...)."
  value       = azurerm_kubernetes_flux_configuration.platform.name
}
