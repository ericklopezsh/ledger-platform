resource "azurerm_resource_group" "this" {
  name     = "rg-ledger-shared"
  location = var.location
  tags     = var.tags
}

# --- Registry name: globally unique, 5-50 chars, letters and digits only ---
# It becomes a public DNS name (<name>.azurecr.io), so a random suffix avoids collisions.
# The suffix lives in state: it stays the same on every apply until you destroy.

resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

resource "azurerm_container_registry" "this" {
  name                = "acrledger${random_string.suffix.result}"
  resource_group_name = azurerm_resource_group.this.name
  location            = var.location
  sku                 = var.sku

  # Admin user = one shared username/password for the whole registry. Off: we use
  # Entra identities (az acr login for us, AcrPull for AKS, OIDC + AcrPush for CI).
  admin_enabled = false

  tags = var.tags
}

data "azurerm_client_config" "current" {}

# Principal IDs of the GitHub identities (layer 0). Lower layers never read upper ones.
data "terraform_remote_state" "identities" {
  backend = "azurerm"
  config = {
    resource_group_name  = var.tfstate_resource_group
    storage_account_name = var.tfstate_storage_account
    container_name       = "tfstate"
    key                  = "identities.tfstate"
    use_azuread_auth     = true
  }
}

# CI pushes images. AcrPush on this registry only, nothing else in Azure.
resource "azurerm_role_assignment" "ci_push" {
  scope                = azurerm_container_registry.this.id
  role_definition_name = "AcrPush"
  principal_id         = data.terraform_remote_state.identities.outputs.principal_ids["ci-push"]
  principal_type       = "ServicePrincipal"
}

# --- Key Vault: app secrets, read by the api pod through Workload Identity ---
# RBAC authorization (no access policies): the same role model as everything else.
# Purge protection: a deleted vault (and its secrets) can't be wiped before retention ends.
# The secret VALUE is never here: `az keyvault secret set` by hand, or it lands in state.

# Accepted risk (docs/security.md): public endpoint. The CSI driver reads from the cluster's
# outbound IP, which changes every session; the fix is a private endpoint.
#trivy:ignore:AZU-0013
resource "azurerm_key_vault" "this" {
  name                       = "kv-ledger-${random_string.suffix.result}"
  location                   = var.location
  resource_group_name        = azurerm_resource_group.this.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  purge_protection_enabled   = true
  soft_delete_retention_days = 7
  tags                       = var.tags
}

resource "azurerm_role_assignment" "admins_kv_officer" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = var.admin_group_object_id
  principal_type       = "Group"
}

# --- Workload identities: used by pods, not by pipelines ---
# Their federated credentials bind to the cluster's OIDC issuer URL, which changes
# with every cluster, so they live in the cluster layer. The identities and their
# roles live here and survive.

locals {
  workload_identities = {
    ledger-api = { role = "Key Vault Secrets User", scope = azurerm_key_vault.this.id }
    kyverno    = { role = "AcrPull", scope = azurerm_container_registry.this.id } # reads cosign signatures
  }
}

resource "azurerm_user_assigned_identity" "workload" {
  for_each            = local.workload_identities
  name                = "id-${each.key}"
  resource_group_name = azurerm_resource_group.this.name
  location            = var.location
  tags                = var.tags
}

resource "azurerm_role_assignment" "workload" {
  for_each             = local.workload_identities
  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = azurerm_user_assigned_identity.workload[each.key].principal_id
  principal_type       = "ServicePrincipal"
}
