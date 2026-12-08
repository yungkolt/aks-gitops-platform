variable "name_suffix" {
  description = "Suffix for resource names, e.g. aksplat-dev."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group for the cluster resource. AKS creates a second, managed resource group (MC_...) for nodes."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "tenant_id" {
  description = "Entra tenant that authenticates kubectl users."
  type        = string
}

variable "nodes_subnet_id" {
  description = "Subnet the nodes are placed in."
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes minor version, e.g. 1.33. null picks the AKS default."
  type        = string
  default     = null
}

variable "node_vm_size" {
  # D2ds_v4: 2 vCPU, 8 GiB, a 50 GiB cache disk and a 75 GiB temp disk, which
  # is what lets the OS disk be ephemeral (no managed disk to pay for).
  # New pay-as-you-go subscriptions can have 0 quota for whole VM families
  # (here: all of v5 in westus3). Check before changing:
  #   az vm list-usage --location <region> -o table
  description = "VM size for the node pool. Must support ephemeral OS disks and have quota in the region."
  type        = string
  default     = "Standard_D2ds_v4"
}

variable "node_os_disk_size_gb" {
  description = "Ephemeral OS disk size. Must fit in the VM's cache (or temp) disk."
  type        = number
  default     = 48
}

variable "node_min_count" {
  description = "Minimum nodes for the autoscaler."
  type        = number
  default     = 1
}

variable "node_max_count" {
  description = "Maximum nodes for the autoscaler. Caps cost."
  type        = number
  default     = 2
}

variable "api_server_authorized_ip_ranges" {
  description = "CIDRs allowed to reach the Kubernetes API, e.g. your home IP as x.x.x.x/32."
  type        = list(string)

  validation {
    # An empty list means "no restriction" to AKS, which is the opposite of
    # what an empty allowlist should mean. Refuse it.
    condition     = length(var.api_server_authorized_ip_ranges) > 0
    error_message = "Provide at least one CIDR. An empty list would leave the API server open to the internet."
  }
}

variable "cluster_admin_object_ids" {
  description = "Entra object IDs (users or groups) granted cluster admin."
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default     = {}
}
