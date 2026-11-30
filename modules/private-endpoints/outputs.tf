output "endpoint_ids" { value = { for k, v in azurerm_private_endpoint.this : k => v.id } }

output "private_ips" {
  description = "The private address of each endpoint (what the service names resolve to inside the VNet)."
  value       = { for k, v in azurerm_private_endpoint.this : k => v.private_service_connection[0].private_ip_address }
}

output "dns_zones" { value = local.zones }
