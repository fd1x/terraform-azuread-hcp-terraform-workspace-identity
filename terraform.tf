terraform {
  required_providers {
    # see https://registry.terraform.io/providers/hashicorp/azuread/3.10.0/docs
    azuread = {
      source  = "hashicorp/azuread"
      version = ">= 3.10.0, < 4.0.0"
    }

    # see https://registry.terraform.io/providers/hashicorp/azurerm/5.13.0/docs
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.13.0, < 6.0.0"
    }

    # see https://registry.terraform.io/providers/hashicorp/tfe/0.83.0/docs
    tfe = {
      source  = "hashicorp/tfe"
      version = ">= 0.83.0, < 1.0.0"
    }
  }

  required_version = ">= 1.16.0, < 2.0.0"
}
