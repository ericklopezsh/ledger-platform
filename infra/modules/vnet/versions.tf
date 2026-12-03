# A module declares which providers it needs, but never configures them
# (no provider block, no backend): the caller does that.
terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.13"
    }
  }
}
