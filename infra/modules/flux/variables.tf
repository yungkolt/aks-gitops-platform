variable "cluster_id" {
  description = "Resource ID of the AKS cluster."
  type        = string
}

variable "git_url" {
  description = "HTTPS URL of the repository Flux pulls desired state from."
  type        = string

  validation {
    condition     = startswith(var.git_url, "https://")
    error_message = "Use an https:// URL so Flux verifies the server's certificate."
  }
}

variable "git_branch" {
  description = "Branch Flux tracks."
  type        = string
  default     = "main"
}
