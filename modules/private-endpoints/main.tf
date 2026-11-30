###############################################################################
# Private endpoints: Key Vault, Blob Storage and the container registry get a
# private address inside the VNet, and their public names resolve to it.
#
#   pod --> kv-xxx.vault.azure.net
#           -> (private DNS zone linked to the VNet) -> 10.20.8.x  --> Key Vault
#
# The point is that the traffic never has to leave the VNet, and the services'
# own firewalls can then refuse everything except the admin's IP. (Service
# endpoints, used before, keep the traffic on Azure's network too, but the
# service still has a public address that the firewall merely filters.)
#
# Terraform on the admin's PC still reaches these services over their public
# address, from the allowed IP, so the firewalls are not switched off entirely.
###############################################################################

locals {
  # one private DNS zone per service type; the names are fixed by Azure
  zones = {
    key_vault    = "privatelink.vaultcore.azure.net"
    storage_blob = "privatelink.blob.core.windows.net"
    registry     = "privatelink.azurecr.io"
  }

  # the sub-resource a private endpoint connects to
  subresources = {
    key_vault    = "vault"
    storage_blob = "blob"
    registry     = "registry"
  }
}

resource "azurerm_private_dns_zone" "this" {
  for_each            = local.zones
  name                = each.value
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "this" {
  for_each              = local.zones
  name                  = "link-${each.key}"
  resource_group_name   = var.resource_group_name
  private_dns_zone_name = azurerm_private_dns_zone.this[each.key].name
  virtual_network_id    = var.vnet_id
  tags                  = var.tags
}

resource "azurerm_private_endpoint" "this" {
  # keys are fixed names, so Terraform can plan this before the target IDs exist
  for_each            = local.zones
  name                = "pe-${var.name_prefix}-${replace(each.key, "_", "-")}"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.subnet_id
  tags                = var.tags

  private_service_connection {
    name                           = "psc-${replace(each.key, "_", "-")}"
    private_connection_resource_id = var.target_ids[each.key]
    subresource_names              = [local.subresources[each.key]]
    is_manual_connection           = false
  }

  # creates the A records in the zone, so the name resolves to the private address
  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [azurerm_private_dns_zone.this[each.key].id]
  }

  depends_on = [azurerm_private_dns_zone_virtual_network_link.this]
}
