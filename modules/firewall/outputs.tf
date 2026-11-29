output "private_ip" { value = azurerm_firewall.this.ip_configuration[0].private_ip_address }
output "public_ip" { value = azurerm_public_ip.firewall.ip_address }

# The cluster must be created after the route exists, or its nodes start with no way out.
output "route_ready" { value = azurerm_subnet_route_table_association.aks.id }
