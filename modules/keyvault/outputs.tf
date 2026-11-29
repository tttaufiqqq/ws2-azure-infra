output "id" { value = azurerm_key_vault.this.id }
output "name" { value = azurerm_key_vault.this.name }
output "uri" { value = azurerm_key_vault.this.vault_uri }

# Depend on this before writing secrets.
output "ready" { value = time_sleep.rbac_propagation.id }
