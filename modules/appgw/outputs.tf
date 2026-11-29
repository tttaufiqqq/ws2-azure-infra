output "fqdn" { value = local.fqdn }
output "url" { value = "https://${local.fqdn}" }
output "public_ip" { value = azurerm_public_ip.this.ip_address }
output "id" { value = azurerm_application_gateway.this.id }
