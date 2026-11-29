###############################################################################
# Backup for the MariaDB VM: a Recovery Services vault and a daily policy.
#
# The managed PostgreSQL and MySQL servers back themselves up (7 days, point in
# time restore). The MariaDB runs on a plain VM, so nothing protects it unless
# this does. The VM backup is crash-consistent: it is like pulling the power and
# starting again, which InnoDB recovers from. docs/restore-drill.md has the
# restore steps, and scripts/mariadb-dump.sh makes a logical dump as a second,
# application-level copy.
###############################################################################

resource "azurerm_recovery_services_vault" "this" {
  name                = "rsv-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "Standard"
  storage_mode_type   = "LocallyRedundant" # cheapest; this is a learning environment
  tags                = var.tags
}

resource "azurerm_backup_policy_vm" "daily" {
  name                = "daily-${var.retention_days}d"
  resource_group_name = var.resource_group_name
  recovery_vault_name = azurerm_recovery_services_vault.this.name
  policy_type         = "V2"
  timezone            = "Singapore Standard Time" # UTC+8, the nearest Windows time zone name to Malaysia

  backup {
    frequency = "Daily"
    time      = "02:00"
  }

  retention_daily {
    count = var.retention_days
  }

  instant_restore_retention_days = 2
}

resource "azurerm_backup_protected_vm" "mariadb" {
  resource_group_name = var.resource_group_name
  recovery_vault_name = azurerm_recovery_services_vault.this.name
  source_vm_id        = var.vm_id
  backup_policy_id    = azurerm_backup_policy_vm.daily.id
}
