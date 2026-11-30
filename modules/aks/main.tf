###############################################################################
# AKS: one small node (the free-trial regional quota is 4 vCPUs in total).
# Free control-plane tier, Azure CNI Overlay, OIDC issuer + Workload Identity,
# API server reachable only from the admin's IP.
###############################################################################

resource "azurerm_kubernetes_cluster" "this" {
  name                = "aks-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  dns_prefix          = "ws2-${var.dns_suffix}"
  kubernetes_version  = var.kubernetes_version
  sku_tier            = "Free"
  tags                = var.tags

  default_node_pool {
    name                         = "system"
    vm_size                      = var.vm_size
    node_count                   = var.node_count
    vnet_subnet_id               = var.subnet_id
    os_disk_size_gb              = 64
    temporary_name_for_rotation  = "tmpsystem"
    only_critical_addons_enabled = false

    upgrade_settings {
      max_surge = "10%"
    }
  }

  identity {
    type = "SystemAssigned"
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    pod_cidr            = "10.244.0.0/16"
    service_cidr        = "10.96.0.0/16"
    dns_service_ip      = "10.96.0.10"
    load_balancer_sku   = "standard"
    outbound_type       = var.outbound_type
  }

  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  # Key Vault CSI driver: mounts vault secrets into pods and can sync them to
  # Kubernetes Secrets. Pods authenticate with Workload Identity, no password.
  key_vault_secrets_provider {
    secret_rotation_enabled  = true
    secret_rotation_interval = "2m"
  }

  dynamic "oms_agent" {
    for_each = var.enable_container_insights ? [1] : []
    content {
      log_analytics_workspace_id      = var.log_analytics_workspace_id
      msi_auth_for_monitoring_enabled = true
    }
  }

  api_server_access_profile {
    authorized_ip_ranges = var.authorized_ip_ranges
  }

  lifecycle {
    ignore_changes = [kubernetes_version]
  }

  depends_on = [terraform_data.route_ready]
}

# Let the kubelet pull images from ACR without any stored credential.
resource "azurerm_role_assignment" "acr_pull" {
  scope                            = var.acr_id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
  skip_service_principal_aad_check = true
}

# An internal load balancer (the Application Gateway's backend) is created in the
# node subnet by the cluster's own identity, so it needs rights on that subnet.
resource "azurerm_role_assignment" "subnet_network_contributor" {
  scope                = var.subnet_id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_kubernetes_cluster.this.identity[0].principal_id
}

# Carries the firewall module's "route exists" signal into the cluster's dependencies.
resource "terraform_data" "route_ready" {
  input = var.route_ready
}
