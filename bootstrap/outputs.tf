output "backend_config" {
  description = "Paste into envs/dev/backend.hcl"
  value       = <<-EOT
    resource_group_name  = "${azurerm_resource_group.state.name}"
    storage_account_name = "${azurerm_storage_account.state.name}"
    container_name       = "${azurerm_storage_container.state.name}"
    key                  = "dev.terraform.tfstate"
    subscription_id      = "${var.subscription_id}"
  EOT
}

# Set these as repository VARIABLES (Settings > Secrets and variables > Actions > Variables).
# None of them is a secret.
output "github_actions_variables" {
  description = "Values for the GitHub Actions repository variables."
  value = var.github_repository == null ? null : {
    AZURE_CLIENT_ID         = azurerm_user_assigned_identity.ci[0].client_id
    AZURE_TENANT_ID         = data.azurerm_client_config.current.tenant_id
    AZURE_SUBSCRIPTION_ID   = var.subscription_id
    TFSTATE_RESOURCE_GROUP  = azurerm_resource_group.state.name
    TFSTATE_STORAGE_ACCOUNT = azurerm_storage_account.state.name
  }
}

# Give this to envs/dev as ci_principal_id so the image workflow may push to the registry.
output "ci_principal_id" {
  value = var.github_repository == null ? null : azurerm_user_assigned_identity.ci[0].principal_id
}
