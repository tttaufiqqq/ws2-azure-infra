output "fqdn" { value = azurerm_mysql_flexible_server.this.fqdn }
output "admin_login" { value = var.admin_login }
output "databases" { value = [for d in azurerm_mysql_flexible_database.this : d.name] }
