###############################################################################
# PostgreSQL Flexible Server for the `users` connection.
# VNet-integrated (delegated subnet + private DNS): no public endpoint at all.
###############################################################################

resource "azurerm_postgresql_flexible_server" "this" {
  name                = "psql-${var.name_prefix}"
  resource_group_name = var.resource_group_name
  location            = var.location
  version             = var.pg_version
  sku_name            = var.sku_name
  storage_mb          = var.storage_mb

  administrator_login    = var.admin_login
  administrator_password = var.admin_password

  delegated_subnet_id           = var.subnet_id
  private_dns_zone_id           = var.private_dns_zone_id
  public_network_access_enabled = false

  backup_retention_days        = 7
  geo_redundant_backup_enabled = false

  tags = var.tags

  # Azure picks an availability zone on create; don't fight it afterwards.
  lifecycle {
    ignore_changes = [zone]
  }

  depends_on = [var.dns_links_ready]
}

resource "azurerm_postgresql_flexible_server_database" "this" {
  for_each  = toset(var.databases)
  name      = each.value
  server_id = azurerm_postgresql_flexible_server.this.id
  charset   = "UTF8"
  collation = "en_US.utf8"
}
