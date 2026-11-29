###############################################################################
# Key Vault with Azure RBAC (no access policies). Firewalled to the admin's IP.
# Purge protection is OFF so `destroy` + rebuild can reuse the name; turn it on
# for anything that matters.
###############################################################################

resource "azurerm_key_vault" "this" {
  name                = var.name
  location            = var.location
  resource_group_name = var.resource_group_name
  tenant_id           = var.tenant_id
  sku_name            = "standard"
  tags                = var.tags

  rbac_authorization_enabled = true
  purge_protection_enabled   = false
  soft_delete_retention_days = 7

  network_acls {
    default_action = "Deny"
    bypass         = "AzureServices"
    ip_rules       = var.allowed_ip_cidrs

    # Subnets (with the Microsoft.KeyVault service endpoint) that may read the vault.
    virtual_network_subnet_ids = var.allowed_subnet_ids
  }
}

# Whoever runs Terraform may write secrets.
resource "azurerm_role_assignment" "admin_secrets_officer" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = var.admin_object_id
}

# Creating the gateway's TLS certificate needs certificate permissions, which
# the Secrets Officer role does not include.
resource "azurerm_role_assignment" "admin_certificates_officer" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Certificates Officer"
  principal_id         = var.admin_object_id
}

# RBAC assignments take a while to propagate; writing a secret right away
# returns 403, so wait before anything else touches the vault.
resource "time_sleep" "rbac_propagation" {
  create_duration = "90s"
  depends_on = [
    azurerm_role_assignment.admin_secrets_officer,
    azurerm_role_assignment.admin_certificates_officer,
  ]
}
