terraform {
  required_version = ">= 1.5"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.0"
    }
  }

  # Same storage account as envs/dev, a different state file:
  #   terraform init "-backend-config=backend.hcl"
  backend "azurerm" {
    use_azuread_auth = true
  }
}
