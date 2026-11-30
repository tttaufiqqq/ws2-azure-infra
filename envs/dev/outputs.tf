output "connections" {
  description = "Where each of the app's five database connections lives. No passwords here: they are in Key Vault."
  value = {
    users     = { engine = "PostgreSQL", host = module.postgres.fqdn, database = "users", user = module.postgres.admin_login }
    shelter   = { engine = "MySQL", host = module.mysql.fqdn, database = "shelter", user = module.mysql.admin_login }
    animals   = { engine = "MySQL", host = module.mysql.fqdn, database = "animals", user = module.mysql.admin_login }
    reporting = { engine = "MySQL", host = module.mysql.fqdn, database = "reporting", user = module.mysql.admin_login }
    booking   = { engine = "MariaDB", host = module.mariadb.private_ip, database = module.mariadb.database_name, user = module.mariadb.app_user }
  }
}

output "key_vault_name" { value = module.keyvault.name }
output "acr_login_server" { value = module.acr.login_server }
output "aks_name" { value = module.aks.name }
output "aks_resource_group" { value = azurerm_resource_group.platform.name }

# Goes into the ConfigMap in the manifests repo (not secrets: there are no keys).
output "images_storage" {
  value = {
    account_name   = module.images.account_name
    container_name = module.images.container_name
  }
}

# Needed by the SecretProviderClass and ServiceAccount in the manifests repo.
# None of these is a secret.
output "workload_identity" {
  value = {
    client_id       = module.workload_identity.client_id
    tenant_id       = data.azurerm_client_config.current.tenant_id
    namespace       = module.workload_identity.namespace
    service_account = module.workload_identity.service_account
    key_vault_name  = module.keyvault.name
  }
}

output "next_steps" {
  value = <<-EOT
    az aks get-credentials -g ${azurerm_resource_group.platform.name} -n ${module.aks.name}
    az keyvault secret show --vault-name ${module.keyvault.name} -n postgres-admin-password --query value -o tsv
  EOT
}

output "app_url" {
  description = "Public address of the app (HTTPS, self-issued certificate)."
  value       = module.appgw.url
}

output "app_public_ip" { value = module.appgw.public_ip }
output "internal_lb_ip" { value = var.internal_lb_ip }

output "private_endpoint_ips" {
  description = "What the Key Vault, Blob Storage and registry names resolve to inside the VNet (empty when private endpoints are off)."
  value       = var.enable_private_endpoints ? module.private_endpoints[0].private_ips : {}
}
