output "vnet_id" { value = azurerm_virtual_network.this.id }
output "aks_subnet_id" { value = azurerm_subnet.aks.id }
output "postgres_subnet_id" { value = azurerm_subnet.postgres.id }
output "mysql_subnet_id" { value = azurerm_subnet.mysql.id }
output "vm_subnet_id" { value = azurerm_subnet.vm.id }
output "aks_cidr" { value = local.cidr.aks }
output "vm_cidr" { value = local.cidr.vm }
output "postgres_dns_zone_id" { value = azurerm_private_dns_zone.postgres.id }
output "mysql_dns_zone_id" { value = azurerm_private_dns_zone.mysql.id }

# Consumers depend on this so the DNS link exists before a server is created.
output "dns_links_ready" {
  value = [
    azurerm_private_dns_zone_virtual_network_link.postgres.id,
    azurerm_private_dns_zone_virtual_network_link.mysql.id,
  ]
}

output "appgw_subnet_id" { value = azurerm_subnet.appgw.id }
output "appgw_cidr" { value = local.cidr.appgw }
output "vnet_name" { value = azurerm_virtual_network.this.name }
output "vnet_cidr" { value = var.vnet_cidr }
output "pe_subnet_id" { value = azurerm_subnet.pe.id }
