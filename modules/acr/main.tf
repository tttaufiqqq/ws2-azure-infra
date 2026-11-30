###############################################################################
# Container registry. Basic SKU by default. Private endpoints need Premium (about
# $1.67 a day against $0.17), so the SKU is a variable.
#
# With restrict_public_access the registry's firewall denies everything except the
# listed addresses (Premium only), and the cluster pulls over the private endpoint.
# Admin user disabled: AKS pulls with its managed identity.
###############################################################################

resource "azurerm_container_registry" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  sku                 = var.sku
  admin_enabled       = false
  tags                = var.tags

  # In this provider version network_rule_set is a list of objects, not a block, so it is built
  # as a value (a dynamic block would not see the module's variables).
  network_rule_set = var.restrict_public_access ? [{
    default_action = "Deny"
    ip_rule        = [for r in var.allowed_ip_ranges : { action = "Allow", ip_range = r }]
  }] : []
}