###############################################################################
# MySQL Flexible Server for the `shelter`, `animals` and `reporting` connections.
# One server, `for_each` over the database names: splitting into one server per
# database later means calling this module once per database instead.
###############################################################################

resource "azurerm_mysql_flexible_server" "this" {
  name                = "mysql-${var.name_prefix}"
  resource_group_name = var.resource_group_name
  location            = var.location
  version             = var.mysql_version
  sku_name            = var.sku_name

  administrator_login    = var.admin_login
  administrator_password = var.admin_password

  delegated_subnet_id = var.subnet_id
  private_dns_zone_id = var.private_dns_zone_id

  backup_retention_days        = 7
  geo_redundant_backup_enabled = false

  storage {
    size_gb           = var.storage_gb
    auto_grow_enabled = true
  }

  tags = var.tags

  lifecycle {
    ignore_changes = [zone]
  }

  depends_on = [var.dns_links_ready]
}

resource "azurerm_mysql_flexible_database" "this" {
  for_each            = toset(var.databases)
  name                = each.value
  resource_group_name = var.resource_group_name
  server_name         = azurerm_mysql_flexible_server.this.name
  charset             = "utf8mb4"
  collation           = "utf8mb4_unicode_ci"
}
