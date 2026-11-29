output "account_name" { value = azurerm_storage_account.this.name }
output "container_name" { value = azurerm_storage_container.images.name }
output "account_id" { value = azurerm_storage_account.this.id }
