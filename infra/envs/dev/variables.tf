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
  default     = "Standard_D2ads_v5"
}

# The next two are per-operator, so they are not in dev.tfvars. CI reads them
# from GitHub repository variables (see terraform.yml); locally, put them in
# operator.auto.tfvars (gitignored, see operator.auto.tfvars.example).

variable "api_server_authorized_ip_ranges" {
  description = "CIDRs allowed to reach the Kubernetes API."
  type        = list(string)
}

variable "cluster_admin_object_ids" {
  description = "Entra object IDs granted AKS RBAC Cluster Admin."
  type        = list(string)
  default     = []
}
