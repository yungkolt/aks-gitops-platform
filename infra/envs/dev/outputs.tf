output "resource_group_name" {
  description = "Resource group holding the dev platform."
  value       = azurerm_resource_group.platform.name
}

output "aks_cluster_name" {
  description = "Name of the AKS cluster."
  value       = module.aks.cluster_name
}

output "aks_oidc_issuer_url" {
  description = "OIDC issuer URL for workload identity."
  value       = module.aks.oidc_issuer_url
}

output "kubeconfig_command" {
  description = "Fetch a kubeconfig that authenticates with Entra ID via kubelogin."
  value       = "az aks get-credentials -g ${azurerm_resource_group.platform.name} -n ${module.aks.cluster_name} --overwrite-existing && kubelogin convert-kubeconfig -l azurecli"
}

output "key_vault_name" {
  description = "Key Vault holding application secrets."
  value       = module.keyvault.name
}

output "key_vault_uri" {
  description = "Key Vault data-plane URI."
  value       = module.keyvault.vault_uri
}

output "flux_status_command" {
  description = "Show Flux configuration compliance from Azure, without kubectl."
  value       = "az k8s-configuration flux show -g ${azurerm_resource_group.platform.name} -c ${module.aks.cluster_name} -t managedClusters -n ${module.flux.configuration_name} --query '{state:complianceState,kustomizations:kustomizations}'"
}
