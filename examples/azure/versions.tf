terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Partial backend: supply the storage account with `-backend-config` at init.
  backend "azurerm" {}
}

provider "azurerm" {
  # The storage account has no public endpoint, so Terraform skips its data-plane reads.
  features {
    storage {
      data_plane_available = false
    }
  }
  subscription_id = var.subscription_id
}
