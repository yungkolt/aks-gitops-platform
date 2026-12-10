# ---------------------------------------------------------------------------
# Flux, installed and configured through ARM (the AKS GitOps extension), not
# through the Kubernetes API. Terraform never needs to reach the cluster's
# API server, so CI stays off the allowlist. See docs/DECISIONS.md (ADR-007).
# ---------------------------------------------------------------------------
resource "azurerm_kubernetes_cluster_extension" "flux" {
  name           = "flux"
  cluster_id     = var.cluster_id
  extension_type = "microsoft.flux"

  # Stable train with minor-version auto-upgrade: Microsoft rolls out patched
  # Flux controllers without a change here.
  release_train = "Stable"

  configuration_settings = {
    # The default, stated so it is visible. Flux refuses cross-namespace
    # references (a HelmRelease in one namespace using a source in another),
    # and reconciles as the flux-applier service account rather than with the
    # controllers' own permissions. See gitops/README.md for what this means
    # for manifests.
    # Image automation controllers stay at their default (off): images are
    # promoted by pull request in Phase 3.
    "multiTenancy.enforce" = "true"
  }
}

# One GitRepository source and two Kustomizations. The Kustomization objects
# live in the cluster, but are owned by this resource: edit them here, not
# with kubectl.
resource "azurerm_kubernetes_flux_configuration" "platform" {
  name       = "platform"
  cluster_id = var.cluster_id
  namespace  = "flux-system"
  scope      = "cluster"

  git_repository {
    # Public repository, so no credentials. A private one would use a
    # read-only deploy key stored in the extension's protected settings.
    url                      = var.git_url
    reference_type           = "branch"
    reference_value          = var.git_branch
    sync_interval_in_seconds = 60
  }

  # Cluster-wide pieces first (namespaces now; monitoring stack in Phase 4).
  kustomizations {
    name                       = "infrastructure"
    path                       = "./gitops/infrastructure"
    sync_interval_in_seconds   = 300
    retry_interval_in_seconds  = 60
    garbage_collection_enabled = true
    wait                       = true
  }

  # Workloads, applied only once infrastructure is Ready.
  kustomizations {
    name                       = "apps"
    path                       = "./gitops/apps"
    depends_on                 = ["infrastructure"]
    sync_interval_in_seconds   = 300
    retry_interval_in_seconds  = 60
    garbage_collection_enabled = true
    wait                       = true
  }

  depends_on = [azurerm_kubernetes_cluster_extension.flux]
}
