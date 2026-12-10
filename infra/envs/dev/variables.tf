variable "environment" {
  description = "Environment name used in resource names and tags."
  type        = string
}

variable "location" {
  description = "Azure region for the environment."
  type        = string
}

variable "project" {
  description = "Short project name used in resource names."
  type        = string
}

variable "tags" {
  description = "Extra tags merged onto every resource."
  type        = map(string)
  default     = {}
}

variable "kubernetes_version" {
  description = "AKS Kubernetes minor version. null picks the AKS default."
  type        = string
  default     = null
}

variable "node_vm_size" {
  description = "VM size for the AKS node pool."
  type        = string
  default     = "Standard_D2ds_v4"
}

variable "gitops_repo_url" {
  description = "Repository Flux reconciles from."
  type        = string
  default     = "https://github.com/yungkolt/aks-gitops-platform"
}

variable "gitops_branch" {
  description = "Branch Flux tracks."
  type        = string
  default     = "main"
}

# The next two are per-operator, so they are not in dev.tfvars. CI reads them
# from GitHub repository variables (see terraform.yml); locally, put them in
# operator.auto.tfvars (gitignored, see operator.auto.tfvars.example).

variable "api_server_authorized_ip_ranges" {
  description = "Operator CIDRs allowed to reach the Kubernetes API and through the Key Vault firewall."
  type        = list(string)
}

variable "cluster_admin_object_ids" {
  description = "Entra object IDs granted AKS RBAC Cluster Admin and Key Vault Secrets Officer."
  type        = list(string)
  default     = []
}
