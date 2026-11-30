###############################################################################
# Egress control: everything the AKS nodes send to the Internet goes through
# Azure Firewall (Basic SKU) and is allowed only if a rule names it.
#
#   AKS subnet --(route table: 0.0.0.0/0 -> firewall)--> Azure Firewall --> Internet
#
# What is NOT affected, on purpose:
#   - traffic inside the VNet (databases, the Application Gateway) uses the
#     more specific system route and never reaches the firewall;
#   - Key Vault and Storage use service endpoints, which also bypass it;
#   - the MariaDB VM keeps its own NAT gateway.
#
# The rules below are the minimum this app needs, found from Microsoft's AKS
# egress documentation. Untested on this subscription: if a pod cannot pull an
# image or reach an address, the firewall log (AzureFirewallApplicationRule /
# AZFWApplicationRule in Log Analytics) names the FQDN that was denied.
###############################################################################

locals {
  cidr_fw   = cidrsubnet(var.vnet_cidr, 10, 28) # 10.20.7.0/26
  cidr_mgmt = cidrsubnet(var.vnet_cidr, 10, 29) # 10.20.7.64/26
}

# The names AzureFirewallSubnet and AzureFirewallManagementSubnet are required.
resource "azurerm_subnet" "firewall" {
  name                 = "AzureFirewallSubnet"
  resource_group_name  = var.resource_group_name
  virtual_network_name = var.vnet_name
  address_prefixes     = [local.cidr_fw]
}

resource "azurerm_subnet" "management" {
  name                 = "AzureFirewallManagementSubnet"
  resource_group_name  = var.resource_group_name
  virtual_network_name = var.vnet_name
  address_prefixes     = [local.cidr_mgmt]
}

resource "azurerm_public_ip" "firewall" {
  name                = "pip-${var.name_prefix}-fw"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.tags
}

# The Basic SKU needs a second address for Microsoft's own management traffic.
resource "azurerm_public_ip" "management" {
  name                = "pip-${var.name_prefix}-fw-mgmt"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = var.tags
}

resource "azurerm_firewall_policy" "this" {
  name                = "fwp-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "Basic"
  tags                = var.tags
}

resource "azurerm_firewall_policy_rule_collection_group" "egress" {
  name               = "egress"
  firewall_policy_id = azurerm_firewall_policy.this.id
  priority           = 200

  # --- Network rules ---------------------------------------------------------
  network_rule_collection {
    name     = "aks-network"
    priority = 100
    action   = "Allow"

    rule {
      name                  = "time-sync"
      protocols             = ["UDP"]
      source_addresses      = [var.aks_cidr]
      destination_addresses = ["*"]
      destination_ports     = ["123"]
    }

    rule {
      name                  = "azure-cloud-https"
      protocols             = ["TCP"]
      source_addresses      = [var.aks_cidr]
      destination_addresses = ["AzureCloud.${var.location}"]
      destination_ports     = ["443", "9000"]
    }

    rule {
      name                  = "azure-cloud-tunnel"
      protocols             = ["UDP"]
      source_addresses      = [var.aks_cidr]
      destination_addresses = ["AzureCloud.${var.location}"]
      destination_ports     = ["1194"]
    }
  }

  # --- Application rules (by name) ---------------------------------------------
  application_rule_collection {
    name     = "aks-required"
    priority = 200
    action   = "Allow"

    # Microsoft's own list of what AKS nodes need (registry, management, updates).
    rule {
      name = "aks-fqdn-tag"
      protocols {
        type = "Http"
        port = 80
      }
      protocols {
        type = "Https"
        port = 443
      }
      source_addresses      = [var.aks_cidr]
      destination_fqdn_tags = ["AzureKubernetesService"]
    }

    rule {
      name = "azure-control-plane"
      protocols {
        type = "Https"
        port = 443
      }
      source_addresses = [var.aks_cidr]
      destination_fqdns = [
        "management.azure.com",
        "login.microsoftonline.com",
        "*.login.microsoft.com",
        "mcr.microsoft.com",
        "*.data.mcr.microsoft.com",
        "packages.microsoft.com",
      ]
    }

    rule {
      name = "azure-data-plane"
      protocols {
        type = "Https"
        port = 443
      }
      source_addresses = [var.aks_cidr]
      destination_fqdns = [
        "*.azurecr.io",            # the project's container registry and its data endpoints
        "*.vault.azure.net",       # Key Vault (normally via the service endpoint)
        "*.blob.core.windows.net", # photo storage (normally via the service endpoint)
      ]
    }

    # What Container Insights needs to send data.
    rule {
      name = "monitoring"
      protocols {
        type = "Https"
        port = 443
      }
      source_addresses = [var.aks_cidr]
      destination_fqdns = [
        "*.ods.opinsights.azure.com",
        "*.oms.opinsights.azure.com",
        "*.monitoring.azure.com",
        "*.ingest.monitor.azure.com",
        "*.handler.control.monitor.azure.com",
        "global.handler.control.monitor.azure.com",
        "dc.services.visualstudio.com",
      ]
    }
  }

  application_rule_collection {
    name     = "platform-and-app"
    priority = 300
    action   = "Allow"

    # Argo CD images and the manifests repository.
    rule {
      name = "argocd-images-and-git"
      protocols {
        type = "Https"
        port = 443
      }
      source_addresses = [var.aks_cidr]
      destination_fqdns = [
        "quay.io",
        "*.quay.io",
        "public.ecr.aws",
        "*.public.ecr.aws",
        "ghcr.io",
        "registry.k8s.io",
        "*.pkg.dev",
        "github.com",
        "*.githubusercontent.com",
      ]
    }

    # The app talks to the ToyyibPay sandbox for payments.
    rule {
      name = "payment-gateway"
      protocols {
        type = "Https"
        port = 443
      }
      source_addresses  = [var.aks_cidr]
      destination_fqdns = ["dev.toyyibpay.com", "toyyibpay.com", "*.toyyibpay.com"]
    }
  }
}

resource "azurerm_firewall" "this" {
  name                = "fw-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku_name            = "AZFW_VNet"
  sku_tier            = "Basic"
  firewall_policy_id  = azurerm_firewall_policy.this.id
  tags                = var.tags

  ip_configuration {
    name                 = "data"
    subnet_id            = azurerm_subnet.firewall.id
    public_ip_address_id = azurerm_public_ip.firewall.id
  }

  management_ip_configuration {
    name                 = "management"
    subnet_id            = azurerm_subnet.management.id
    public_ip_address_id = azurerm_public_ip.management.id
  }

  depends_on = [azurerm_firewall_policy_rule_collection_group.egress]
}

# --- Send the AKS subnet's default route to the firewall ---------------------------
resource "azurerm_route_table" "aks" {
  name                = "rt-${var.name_prefix}-aks"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  route {
    name                   = "default-via-firewall"
    address_prefix         = "0.0.0.0/0"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = azurerm_firewall.this.ip_configuration[0].private_ip_address
  }
}

resource "azurerm_subnet_route_table_association" "aks" {
  subnet_id      = var.aks_subnet_id
  route_table_id = azurerm_route_table.aks.id
}

resource "azurerm_monitor_diagnostic_setting" "this" {
  count                          = var.enable_diagnostics ? 1 : 0
  name                           = "to-log-analytics"
  target_resource_id             = azurerm_firewall.this.id
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  log_analytics_destination_type = "Dedicated"

  enabled_log {
    category = "AZFWApplicationRule"
  }
  enabled_log {
    category = "AZFWNetworkRule"
  }
  enabled_log {
    category = "AZFWThreatIntel"
  }
}
