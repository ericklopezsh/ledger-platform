variable "location" {
  description = "Azure region. Same region for every layer."
  type        = string
  default     = "eastus2"
}

variable "sku" {
  description = "Basic is enough to learn. Premium adds geo-replication, private endpoints and disabling public access"
  type        = string
  default     = "Basic"

  validation {
    condition     = contains(["Basic", "Standard", "Premium"], var.sku)
    error_message = "sku must be Basic, Standard or Premium."
  }
}

variable "tags" {
  description = "Tags applied to every resource. Tags are not inherited from the resource group."
  type        = map(string)
  default = {
    project    = "ledger"
    layer      = "shared"
    managed-by = "terraform"
    owner      = "ericklopezsh"
  }
}

variable "tfstate_storage_account" {
  description = "Storage account holding the state (from infra/backend.hcl). Used to read the identities layer's outputs."
  type        = string
}

variable "tfstate_resource_group" {
  type    = string
  default = "rg-ledger-tfstate"
}

variable "admin_group_object_id" {
  description = "Entra group ledger-aks-admins. Gets Key Vault Secrets Officer to create the app secret by hand. A group, not the caller: in CI the caller is id-tf-apply."
  type        = string
}
