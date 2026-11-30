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
  }
}
