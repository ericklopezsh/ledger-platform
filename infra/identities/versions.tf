terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.13"
    }
  }

  backend "azurerm" {
    key = "identities.tfstate"
  }
}

provider "azurerm" {
  features {}
}
