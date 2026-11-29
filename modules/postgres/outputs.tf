output "fqdn" { value = azurerm_postgresql_flexible_server.this.fqdn }
output "admin_login" { value = var.admin_login }
output "databases" { value = [for d in azurerm_postgresql_flexible_server_database.this : d.name] }
