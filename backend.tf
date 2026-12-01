terraform {
  backend "azurerm" {
    resource_group_name  = "rg-tfstate"
    storage_account_name = "sttfstate315"
    container_name       = "tfstate"
    key                  = "vpn.tfstate"
  }
}
