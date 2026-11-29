output "client_id" { value = azurerm_user_assigned_identity.this.client_id }
output "principal_id" { value = azurerm_user_assigned_identity.this.principal_id }
output "namespace" { value = var.namespace }
output "service_account" { value = var.service_account }
