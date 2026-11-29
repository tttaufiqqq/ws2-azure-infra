###############################################################################
# Container registry. Basic SKU (Premium is needed for private endpoints, and
# costs far more). Admin user disabled: AKS pulls with its managed identity.
###############################################################################

resource "azurerm_container_registry" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = var.tags
}
