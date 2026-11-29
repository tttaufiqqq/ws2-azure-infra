###############################################################################
# MariaDB on a VM for the `booking` connection (no managed MariaDB on Azure).
# No public IP. Ubuntu 24.04 ships MariaDB 10.11, the version the app targets.
#
# Two-step setup so no secret lands in cloud-init/custom_data:
#   1. cloud-init installs and starts MariaDB (no secrets involved).
#   2. a run-command creates the database and user; the password is passed as
#      a *protected* parameter, which Azure does not echo back in the API.
###############################################################################

resource "azurerm_network_interface" "this" {
  name                = "nic-${var.name_prefix}-mariadb"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = var.subnet_id
    private_ip_address_allocation = "Dynamic"
  }
}

resource "azurerm_linux_virtual_machine" "this" {
  name                = "vm-${var.name_prefix}-mariadb"
  computer_name       = "mariadb-booking"
  resource_group_name = var.resource_group_name
  location            = var.location
  size                = var.vm_size
  admin_username      = var.admin_username
  tags                = var.tags

  network_interface_ids = [azurerm_network_interface.this.id]

  disable_password_authentication = true

  admin_ssh_key {
    username   = var.admin_username
    public_key = var.ssh_public_key
  }

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
    disk_size_gb         = 64
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  custom_data = base64encode(file("${path.module}/cloud-init.yaml"))

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_virtual_machine_run_command" "create_booking_db" {
  name               = "create-booking-db"
  location           = var.location
  virtual_machine_id = azurerm_linux_virtual_machine.this.id
  tags               = var.tags

  source {
    script = file("${path.module}/create-database.sh")
  }

  parameter {
    name  = "DB_NAME"
    value = var.database_name
  }

  parameter {
    name  = "DB_USER"
    value = var.app_user
  }

  parameter {
    name  = "ALLOWED_HOST"
    value = var.allowed_host_pattern
  }

  protected_parameter {
    name  = "DB_PASSWORD"
    value = var.app_password
  }
}
