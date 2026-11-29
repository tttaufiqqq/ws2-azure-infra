output "private_ip" { value = azurerm_network_interface.this.private_ip_address }
output "vm_id" { value = azurerm_linux_virtual_machine.this.id }
output "vm_name" { value = azurerm_linux_virtual_machine.this.name }
output "database_name" { value = var.database_name }
output "app_user" { value = var.app_user }
