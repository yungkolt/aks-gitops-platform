# ---------------------------------------------------------------------------
# Control-plane identity. User-assigned (not system-assigned) so we can grant
# it Network Contributor on the node subnet *before* the cluster exists. AKS
# needs that to manage the NICs and load balancer in a VNet it does not own.
# ---------------------------------------------------------------------------
resource "azurerm_user_assigned_identity" "control_plane" {
  name                = "id-aks-${var.name_suffix}"
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags
}

resource "azurerm_role_assignment" "control_plane_network" {
  scope                            = var.nodes_subnet_id
  role_definition_name             = "Network Contributor"
  principal_id                     = azurerm_user_assigned_identity.control_plane.principal_id
  skip_service_principal_aad_check = true
}

resource "azurerm_kubernetes_cluster" "this" {
  # Lab tradeoffs, each recorded so the skip is deliberate rather than silent.
  # checkov:skip=CKV_AZURE_6:Ranges come from a variable checkov cannot see; its validation rejects an empty list
  # checkov:skip=CKV_AZURE_115:Public API restricted by authorized IP ranges and Entra-only auth (ADR-006)
  # checkov:skip=CKV_AZURE_4:Container Insights is added with observability in Phase 4
  # checkov:skip=CKV_AZURE_116:Azure Policy add-on is enabled in Phase 5 (hardening)
  # checkov:skip=CKV_AZURE_170:Free tier; the paid SLA is not worth it for a lab
  # checkov:skip=CKV_AZURE_117:Platform-managed disk encryption is sufficient for a lab
  # checkov:skip=CKV_AZURE_227:Encryption at host needs a subscription feature flag; out of scope
  # checkov:skip=CKV_AZURE_232:Single node pool runs both system and user workloads to save cost
  # checkov:skip=CKV_AZURE_172:Secrets Store CSI driver not used; the app reads Key Vault directly with workload identity (ADR-008)
  name                = "aks-${var.name_suffix}"
  resource_group_name = var.resource_group_name
  location            = var.location
  dns_prefix          = "aks-${var.name_suffix}"
  kubernetes_version  = var.kubernetes_version
  sku_tier            = "Free"
  tags                = var.tags

  # Keep the cluster on the latest patch of its minor version, and the node
  # OS image fresh, without us doing anything.
  automatic_upgrade_channel = "patch"
  node_os_upgrade_channel   = "NodeImage"

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.control_plane.id]
  }

  default_node_pool {
    name                        = "system"
    vm_size                     = var.node_vm_size
    vnet_subnet_id              = var.nodes_subnet_id
    auto_scaling_enabled        = true
    min_count                   = var.node_min_count
    max_count                   = var.node_max_count
    node_count                  = var.node_min_count
    max_pods                    = 110
    os_sku                      = "AzureLinux"
    os_disk_type                = "Ephemeral"
    os_disk_size_gb             = var.node_os_disk_size_gb
    temporary_name_for_rotation = "systemtmp"

    upgrade_settings {
      max_surge = "10%"
    }
  }

  # Azure CNI Overlay: nodes take VNet IPs, pods take IPs from pod_cidr,
  # which never touches the VNet. Cilium (eBPF) is the dataplane and also
  # enforces NetworkPolicy, which we use in Phase 5.
  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
    pod_cidr            = "192.168.0.0/16"
    service_cidr        = "172.16.0.0/16"
    dns_service_ip      = "172.16.0.10"
    load_balancer_sku   = "standard"
    outbound_type       = "loadBalancer"
  }

  # The API server has a public endpoint, but only these CIDRs can reach it.
  api_server_access_profile {
    authorized_ip_ranges = var.api_server_authorized_ip_ranges
  }

  # Entra ID is the only way in: no static admin kubeconfig, and Kubernetes
  # authorization is done with Azure role assignments (see below).
  local_account_disabled = true

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled = true
    tenant_id          = var.tenant_id
  }

  # Workload identity: the cluster publishes an OIDC issuer, and pods trade
  # their service-account token for an Entra token. Used by the app in Phase 3.
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  depends_on = [azurerm_role_assignment.control_plane_network]

  lifecycle {
    # The autoscaler owns the node count after creation.
    ignore_changes = [default_node_pool[0].node_count]
  }
}

# ---------------------------------------------------------------------------
# Who may use kubectl. With Azure RBAC for Kubernetes, these Azure role
# assignments replace ClusterRoleBindings for humans.
# ---------------------------------------------------------------------------
resource "azurerm_role_assignment" "cluster_admins" {
  for_each = toset(var.cluster_admin_object_ids)

  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = each.value
}
