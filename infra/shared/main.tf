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
