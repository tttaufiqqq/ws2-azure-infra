data "azurerm_client_config" "current" {}

resource "random_string" "suffix" {
  length  = 4
  special = false
  upper   = false
}

locals {
  project     = "ws2"
  name_prefix = "${local.project}-${var.environment}-${var.region_code}"
  suffix      = random_string.suffix.result

  tags = merge({
    project     = local.project
    environment = var.environment
    managed_by  = "terraform"
    purpose     = "learning"
  }, var.extra_tags)
}

# --- Resource groups, one per layer so each can be reasoned about on its own --
resource "azurerm_resource_group" "network" {
  name     = "rg-${local.name_prefix}-network"
  location = var.location
  tags     = local.tags
}

resource "azurerm_resource_group" "data" {
  name     = "rg-${local.name_prefix}-data"
  location = var.location
  tags     = local.tags
}

resource "azurerm_resource_group" "platform" {
  name     = "rg-${local.name_prefix}-platform"
  location = var.location
  tags     = local.tags
}

# --- Network -----------------------------------------------------------------
module "network" {
  source              = "../../modules/network"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.network.name
  tags                = local.tags
  enable_nat_gateway  = var.enable_nat_gateway
}

# --- Secrets: generated here, stored in Key Vault, never written to the repo --
resource "random_password" "postgres" {
  length           = 24
  special          = true
  override_special = "_-"
}

resource "random_password" "mysql" {
  length           = 24
  special          = true
  override_special = "_-"
}

resource "random_password" "mariadb" {
  length           = 24
  special          = true
  override_special = "_-"
}

module "keyvault" {
  source              = "../../modules/keyvault"
  name                = "kv-${local.name_prefix}-${local.suffix}"
  location            = var.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.tags
  tenant_id           = data.azurerm_client_config.current.tenant_id
  admin_object_id     = data.azurerm_client_config.current.object_id
  allowed_ip_cidrs    = [var.admin_ip]
  allowed_subnet_ids  = var.enable_private_endpoints ? [] : [module.network.aks_subnet_id]
}

# Laravel's APP_KEY: 32 random bytes in the format Laravel expects. Generated
# here so it never has to be copied by hand or committed anywhere.
resource "random_id" "app_key" {
  byte_length = 32
}

resource "azurerm_key_vault_secret" "app_key" {
  name         = "laravel-app-key"
  value        = "base64:${random_id.app_key.b64_std}"
  key_vault_id = module.keyvault.id
  depends_on   = [module.keyvault]
}

resource "azurerm_key_vault_secret" "postgres_password" {
  name         = "postgres-admin-password"
  value        = random_password.postgres.result
  key_vault_id = module.keyvault.id
  depends_on   = [module.keyvault]
}

resource "azurerm_key_vault_secret" "mysql_password" {
  name         = "mysql-admin-password"
  value        = random_password.mysql.result
  key_vault_id = module.keyvault.id
  depends_on   = [module.keyvault]
}

resource "azurerm_key_vault_secret" "mariadb_password" {
  name         = "mariadb-booking-password"
  value        = random_password.mariadb.result
  key_vault_id = module.keyvault.id
  depends_on   = [module.keyvault]
}

# ToyyibPay (sandbox). Values come from terraform.tfvars, not from the code.
resource "azurerm_key_vault_secret" "toyyibpay_key" {
  name         = "toyyibpay-key"
  value        = var.toyyibpay_key
  key_vault_id = module.keyvault.id
  depends_on   = [module.keyvault]
}

resource "azurerm_key_vault_secret" "toyyibpay_category" {
  name         = "toyyibpay-category"
  value        = var.toyyibpay_category
  key_vault_id = module.keyvault.id
  depends_on   = [module.keyvault]
}

# --- Data layer: three engines, five logical databases ----------------------
module "postgres" {
  source              = "../../modules/postgres"
  name_prefix         = "${local.name_prefix}-${local.suffix}"
  location            = var.location
  resource_group_name = azurerm_resource_group.data.name
  tags                = local.tags
  subnet_id           = module.network.postgres_subnet_id
  private_dns_zone_id = module.network.postgres_dns_zone_id
  dns_links_ready     = module.network.dns_links_ready
  admin_password      = random_password.postgres.result
  sku_name            = var.postgres_sku
  databases           = ["users"]
}

module "mysql" {
  source              = "../../modules/mysql"
  name_prefix         = "${local.name_prefix}-${local.suffix}"
  location            = var.location
  resource_group_name = azurerm_resource_group.data.name
  tags                = local.tags
  subnet_id           = module.network.mysql_subnet_id
  private_dns_zone_id = module.network.mysql_dns_zone_id
  dns_links_ready     = module.network.dns_links_ready
  admin_password      = random_password.mysql.result
  sku_name            = var.mysql_sku
  databases           = ["shelter", "animals", "reporting"]
}

module "mariadb" {
  source               = "../../modules/mariadb-vm"
  name_prefix          = local.name_prefix
  location             = var.location
  resource_group_name  = azurerm_resource_group.data.name
  tags                 = local.tags
  subnet_id            = module.network.vm_subnet_id
  vm_size              = var.vm_size
  ssh_public_key       = var.ssh_public_key
  app_password         = random_password.mariadb.result
  allowed_host_pattern = "10.20.%"

  # The VM needs the NAT gateway to reach the apt mirrors.
  depends_on = [module.network]
}

# --- Monitoring: created before the cluster so the cluster can send to it ----------
module "monitoring" {
  source              = "../../modules/monitoring"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.tags
  subscription_id     = var.subscription_id
  aks_id              = module.aks.id
  key_vault_id        = module.keyvault.id
  appgw_id            = module.appgw.id
  mariadb_vm_id       = module.mariadb.vm_id
  alert_email         = var.alert_email
  budget_amount       = var.budget_amount
}

# --- Backup for the MariaDB VM -------------------------------------------------------
module "backup" {
  source              = "../../modules/backup"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.data.name
  tags                = local.tags
  vm_id               = module.mariadb.vm_id
}

# --- Platform: registry + AKS -------------------------------------------------
module "acr" {
  source              = "../../modules/acr"
  name                = "acr${local.project}${var.environment}${var.region_code}${local.suffix}"
  location            = var.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.tags

  # Private endpoints need Premium; the registry's firewall then admits only the admin's IP
  sku                    = var.enable_private_endpoints ? "Premium" : "Basic"
  restrict_public_access = var.enable_private_endpoints
  allowed_ip_ranges      = ["${var.admin_ip}/32"]
}

# --- Egress firewall ----------------------------------------------------------------
module "firewall" {
  count               = var.enable_firewall ? 1 : 0
  source              = "../../modules/firewall"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.network.name
  tags                = local.tags
  sku_tier            = var.firewall_sku
  vnet_name           = module.network.vnet_name
  vnet_cidr           = module.network.vnet_cidr
  aks_subnet_id       = module.network.aks_subnet_id
  aks_cidr            = module.network.aks_cidr

  enable_diagnostics         = true
  log_analytics_workspace_id = module.monitoring.workspace_id
}

# The image workflow in GitHub Actions pushes to the registry as this identity.
resource "azurerm_role_assignment" "ci_acr_push" {
  count                = var.ci_principal_id == null ? 0 : 1
  scope                = module.acr.id
  role_definition_name = "AcrPush"
  principal_id         = var.ci_principal_id
}

module "aks" {
  source              = "../../modules/aks"
  name_prefix         = local.name_prefix
  dns_suffix          = local.suffix
  location            = var.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.tags
  subnet_id           = module.network.aks_subnet_id
  acr_id              = module.acr.id
  vm_size             = var.vm_size
  # With the firewall on, the nodes reach the API server FROM THE FIREWALL'S PUBLIC IP, so that
  # address must be on the list or the nodes cannot join (found by the first apply: the VM
  # extension failed with "unable to establish connection to Kubernetes API server").
  authorized_ip_ranges = concat(
    ["${var.admin_ip}/32"],
    var.enable_firewall ? ["${module.firewall[0].public_ip}/32"] : [],
  )

  enable_container_insights  = true
  log_analytics_workspace_id = module.monitoring.workspace_id

  # With the firewall on, nodes leave through it; the route must exist before they start.
  outbound_type = var.enable_firewall ? "userDefinedRouting" : "loadBalancer"
  route_ready   = var.enable_firewall ? module.firewall[0].route_ready : null
}

# --- Edge: WAF + TLS in front of the app --------------------------------------
locals {
  app_domain_label = coalesce(var.app_domain_label, "ws2-shelter-${local.suffix}")
}

module "appgw" {
  source              = "../../modules/appgw"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.network.name
  tags                = local.tags
  subnet_id           = module.network.appgw_subnet_id
  backend_ip          = var.internal_lb_ip
  domain_label        = local.app_domain_label
  key_vault_id        = module.keyvault.id
  key_vault_ready     = module.keyvault.ready
  waf_mode            = var.waf_mode

  enable_diagnostics         = true
  log_analytics_workspace_id = module.monitoring.workspace_id

  allowed_client_ips = var.allow_everyone ? [] : distinct(concat([var.admin_ip], var.public_allowed_ips))
}

# --- Pods -> Key Vault, without any stored credential --------------------------
module "workload_identity" {
  source              = "../../modules/workload-identity"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.platform.name
  tags                = local.tags
  oidc_issuer_url     = module.aks.oidc_issuer_url
  key_vault_id        = module.keyvault.id
  namespace           = "shelter"
  service_account     = "shelter-app"
}

# --- Photos: private Blob Storage, replacing Cloudinary ------------------------
module "images" {
  source               = "../../modules/storage-images"
  name                 = "st${local.project}img${var.region_code}${local.suffix}"
  location             = var.location
  resource_group_name  = azurerm_resource_group.platform.name
  tags                 = local.tags
  container_name       = "shelter-images"
  writer_principal_id  = module.workload_identity.principal_id
  reader_principal_ids = [data.azurerm_client_config.current.object_id]
  allowed_subnet_ids   = var.enable_private_endpoints ? [] : [module.network.aks_subnet_id]
  allowed_ip_addresses = [var.admin_ip]
}

# --- Hardening: Defender plans and policy ----------------------------------------------
module "hardening" {
  count           = var.enable_hardening ? 1 : 0
  source          = "../../modules/hardening"
  location        = var.location
  enable_defender = var.enable_defender

  resource_group_ids = {
    network  = azurerm_resource_group.network.id
    data     = azurerm_resource_group.data.id
    platform = azurerm_resource_group.platform.id
  }
}

# --- Private endpoints for Key Vault, Blob Storage and the registry ----------------------
module "private_endpoints" {
  count               = var.enable_private_endpoints ? 1 : 0
  source              = "../../modules/private-endpoints"
  name_prefix         = local.name_prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.network.name
  tags                = local.tags
  vnet_id             = module.network.vnet_id
  subnet_id           = module.network.pe_subnet_id

  target_ids = {
    key_vault    = module.keyvault.id
    storage_blob = module.images.account_id
    registry     = module.acr.id
  }
}
