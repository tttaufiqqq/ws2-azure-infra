###############################################################################
# Blob Storage for the app's photos (animals and stray reports), replacing
# Cloudinary. Locked down on purpose:
#
#   - no storage account keys at all (shared_access_key_enabled = false): the
#     only way in is an Entra ID identity with a role
#   - no anonymous access, ever (allow_nested_items_to_be_public = false)
#   - the firewall denies everything except the AKS subnet (service endpoint)
#     and the admin's IP
#   - only the app's Workload Identity can read and write, and only in this one
#     container; browsers never talk to storage, the app streams the images
###############################################################################

resource "azurerm_storage_account" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags

  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = "LRS"

  min_tls_version                 = "TLS1_2"
  https_traffic_only_enabled      = true
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = false
  default_to_oauth_authentication = true

  # Reachable only through the rules below; the default is deny.
  public_network_access_enabled = true

  # Recover from an accidental overwrite or delete.
  blob_properties {
    versioning_enabled = true

    delete_retention_policy {
      days = 7
    }
    container_delete_retention_policy {
      days = 7
    }
  }

  network_rules {
    default_action             = "Deny"
    bypass                     = ["AzureServices"]
    virtual_network_subnet_ids = var.allowed_subnet_ids
    ip_rules                   = var.allowed_ip_addresses
  }
}

resource "azurerm_storage_container" "images" {
  name                  = var.container_name
  storage_account_id    = azurerm_storage_account.this.id
  container_access_type = "private"
}

# The app: read, write and delete blobs in this one container only.
resource "azurerm_role_assignment" "writer" {
  scope                = azurerm_storage_container.images.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = var.writer_principal_id
}

# Humans (for checking uploads from the CLI): read only.
resource "azurerm_role_assignment" "readers" {
  for_each             = toset(var.reader_principal_ids)
  scope                = azurerm_storage_container.images.id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = each.value
}
