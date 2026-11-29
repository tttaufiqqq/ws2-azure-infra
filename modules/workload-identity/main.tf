###############################################################################
# An Azure identity that one Kubernetes service account may become, with
# read-only access to Key Vault secrets. No password exists anywhere:
#
#   pod -> service account token (signed by the cluster)
#       -> Entra ID checks it against this federated credential
#       -> pod receives an Azure token for this identity
#       -> Key Vault CSI driver reads secrets with it
###############################################################################

resource "azurerm_user_assigned_identity" "this" {
  name                = "id-${var.name_prefix}-app"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

# Trust exactly one service account in exactly one namespace of this cluster.
resource "azurerm_federated_identity_credential" "this" {
  name                      = "fic-${var.namespace}-${var.service_account}"
  user_assigned_identity_id = azurerm_user_assigned_identity.this.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = var.oidc_issuer_url
  subject                   = "system:serviceaccount:${var.namespace}:${var.service_account}"
}

# Read secrets only: cannot create, change or delete them.
resource "azurerm_role_assignment" "secrets_user" {
  scope                = var.key_vault_id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.this.principal_id
}
