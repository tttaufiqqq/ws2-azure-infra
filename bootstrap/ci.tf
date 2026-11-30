###############################################################################
# Identity for GitHub Actions, with no stored secret.
#
#   workflow run --(OIDC token signed by GitHub)--> Entra ID checks it against
#   the federated credentials below --> the run receives a short-lived Azure token
#
# A user-assigned managed identity is used instead of an app registration, so no
# directory (Entra) permission is needed to create it.
#
# What it may do: read the subscription, and read and write the Terraform state
# (a plan has to take the state lock). It cannot create or change resources, so
# a pull request can show a plan but cannot deploy anything. The image build
# workflow gets AcrPush on the registry from envs/dev (ci_principal_id).
###############################################################################

locals {
  subject_prefix = coalesce(var.github_subject_prefix, "repo:${var.github_repository}")
}

resource "azurerm_user_assigned_identity" "ci" {
  count               = var.github_repository == null ? 0 : 1
  name                = "id-${var.project}-${var.environment}-${var.region_code}-ci"
  location            = azurerm_resource_group.state.location
  resource_group_name = azurerm_resource_group.state.name
  tags                = var.tags
}

# One credential per kind of workflow trigger. The subject must match exactly.
resource "azurerm_federated_identity_credential" "main_branch" {
  count                     = var.github_repository == null ? 0 : 1
  name                      = "github-main"
  user_assigned_identity_id = azurerm_user_assigned_identity.ci[0].id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = "https://token.actions.githubusercontent.com"
  subject                   = "${local.subject_prefix}:ref:refs/heads/main"
}

resource "azurerm_federated_identity_credential" "pull_request" {
  count                     = var.github_repository == null ? 0 : 1
  name                      = "github-pull-request"
  user_assigned_identity_id = azurerm_user_assigned_identity.ci[0].id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = "https://token.actions.githubusercontent.com"
  subject                   = "${local.subject_prefix}:pull_request"
}

resource "azurerm_role_assignment" "ci_reader" {
  count                = var.github_repository == null ? 0 : 1
  scope                = "/subscriptions/${var.subscription_id}"
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.ci[0].principal_id
}

resource "azurerm_role_assignment" "ci_state" {
  count                = var.github_repository == null ? 0 : 1
  scope                = azurerm_storage_account.state.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.ci[0].principal_id
}
