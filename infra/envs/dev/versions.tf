terraform {
  required_version = ">= 1.9.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.20"
    }
  }

  # Partial configuration; values come from backend.hcl, which the bootstrap
  # stack generates:  terraform init -backend-config=backend.hcl
  backend "azurerm" {}
}

provider "azurerm" {
  features {
    key_vault {
      # The vault has purge protection, so destroy only soft-deletes it, and
      # the next apply recovers it with its secrets. Stated explicitly so
      # nobody flips these expecting a clean slate. See ADR-008.
      purge_soft_delete_on_destroy    = false
      recover_soft_deleted_key_vaults = true
    }
  }

  # subscription_id is read from ARM_SUBSCRIPTION_ID so the same code runs
  # locally and in CI without editing.

  # The plan identity is Reader only and cannot register resource providers.
  # Required providers are registered once during bootstrap (see RUNBOOK).
  resource_provider_registrations = "none"

  storage_use_azuread = true
}
