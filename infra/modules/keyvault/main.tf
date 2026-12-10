# ---------------------------------------------------------------------------
# Key Vault for application secrets. See docs/DECISIONS.md (ADR-008).
#
#   - RBAC mode: data-plane access is Azure role assignments, not access
#     policies, so it is managed the same way as everything else.
#   - Purge protection on: `terraform destroy` only soft-deletes the vault.
#     The next apply recovers it (provider feature, see envs/dev/versions.tf)
#     with its secrets, so secret values never pass through Terraform.
#   - Firewall: deny by default; admit the operator's IPs and the AKS node
#     subnet (service endpoint). Management-plane calls from CI are not
#     subject to the firewall.
# ---------------------------------------------------------------------------
resource "azurerm_key_vault" "this" {
  # checkov:skip=CKV_AZURE_189:Public endpoint kept, behind a deny-by-default firewall; private endpoint is Phase 5
  # checkov:skip=CKV2_AZURE_32:Private endpoint is Phase 5 (hardening)
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  tenant_id           = var.tenant_id
  sku_name            = "standard"
  tags                = var.tags

  rbac_authorization_enabled = true

  # Cannot be turned off once on, and the retention period is fixed at
  # creation. 7 days is the minimum: a vault left deleted longer than that is
  # purged by Azure and comes back empty.
  purge_protection_enabled   = true
  soft_delete_retention_days = 7

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"

    # Key Vault stores single addresses without the /32, so strip it to keep
    # the plan from showing a change on every run.
    ip_rules                   = [for cidr in var.allowed_ip_ranges : trimsuffix(cidr, "/32")]
    virtual_network_subnet_ids = var.allowed_subnet_ids
  }
}

# People who manage secret values (az keyvault secret set). Workloads get the
# read-only "Key Vault Secrets User" role on their own identity in Phase 3.
resource "azurerm_role_assignment" "secrets_officers" {
  for_each = toset(var.secrets_officer_object_ids)

  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = each.value
}
