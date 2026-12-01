###############################################################################
# Monitoring: one Log Analytics workspace, Container Insights for the cluster,
# audit logs for Key Vault, a few alerts and a subscription budget.
#
# Alerts and the budget only exist when alert_email is set. The address is a
# personal detail, so it lives in the git-ignored terraform.tfvars.
###############################################################################

resource "azurerm_log_analytics_workspace" "this" {
  name                = "log-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "PerGB2018"
  retention_in_days   = var.retention_days
  daily_quota_gb      = var.daily_quota_gb
  tags                = var.tags
}

# --- Container Insights ----------------------------------------------------------
# The cluster's monitoring add-on (oms_agent, set in the aks module) sends data
# according to this rule. Only the app, Argo CD and kube-system are collected:
# the single node has little memory to spare and Log Analytics bills per GB.
resource "azurerm_monitor_data_collection_rule" "container_insights" {
  name                = "dcr-${var.name_prefix}-containers"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  destinations {
    log_analytics {
      workspace_resource_id = azurerm_log_analytics_workspace.this.id
      name                  = "ciworkspace"
    }
  }

  data_flow {
    streams      = ["Microsoft-ContainerInsights-Group-Default"]
    destinations = ["ciworkspace"]
  }

  data_sources {
    extension {
      name           = "ContainerInsightsExtension"
      extension_name = "ContainerInsights"
      streams        = ["Microsoft-ContainerInsights-Group-Default"]
      extension_json = jsonencode({
        dataCollectionSettings = {
          interval               = "1m"
          namespaceFilteringMode = "Include"
          namespaces             = ["kube-system", "argocd", "shelter"]
          enableContainerLogV2   = true
        }
      })
    }
  }
}

# The association must have exactly this name for Container Insights.
resource "azurerm_monitor_data_collection_rule_association" "aks" {
  name                    = "ContainerInsightsExtension"
  target_resource_id      = var.aks_id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.container_insights.id
}

# --- Key Vault audit log -----------------------------------------------------------
resource "azurerm_monitor_diagnostic_setting" "key_vault" {
  name                       = "to-log-analytics"
  target_resource_id         = var.key_vault_id
  log_analytics_workspace_id = azurerm_log_analytics_workspace.this.id

  enabled_log {
    category = "AuditEvent"
  }
  enabled_metric {
    category = "AllMetrics"
  }
}

# --- Alerts ------------------------------------------------------------------------
resource "azurerm_monitor_action_group" "email" {
  count               = var.alert_email == null ? 0 : 1
  name                = "ag-${var.name_prefix}"
  resource_group_name = var.resource_group_name
  short_name          = "ws2alerts"
  tags                = var.tags

  email_receiver {
    name          = "owner"
    email_address = var.alert_email
  }
}

resource "azurerm_monitor_metric_alert" "node_cpu" {
  count               = var.alert_email == null ? 0 : 1
  name                = "alert-${var.name_prefix}-node-cpu"
  resource_group_name = var.resource_group_name
  scopes              = [var.aks_id]
  description         = "Average node CPU above 85% for 15 minutes."
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = var.tags

  criteria {
    metric_namespace = "Microsoft.ContainerService/managedClusters"
    metric_name      = "node_cpu_usage_percentage"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 85
  }

  action {
    action_group_id = azurerm_monitor_action_group.email[0].id
  }
}

resource "azurerm_monitor_metric_alert" "node_memory" {
  count               = var.alert_email == null ? 0 : 1
  name                = "alert-${var.name_prefix}-node-memory"
  resource_group_name = var.resource_group_name
  scopes              = [var.aks_id]
  description         = "Node memory (working set) above 90% for 15 minutes. The single node is small, so this one matters most."
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = var.tags

  criteria {
    metric_namespace = "Microsoft.ContainerService/managedClusters"
    metric_name      = "node_memory_working_set_percentage"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 90
  }

  action {
    action_group_id = azurerm_monitor_action_group.email[0].id
  }
}

resource "azurerm_monitor_metric_alert" "gateway_unhealthy" {
  count               = var.alert_email == null ? 0 : 1
  name                = "alert-${var.name_prefix}-gateway-unhealthy"
  resource_group_name = var.resource_group_name
  scopes              = [var.appgw_id]
  description         = "The gateway sees no healthy app pod: the site is down."
  severity            = 1
  frequency           = "PT1M"
  window_size         = "PT5M"
  tags                = var.tags

  criteria {
    metric_namespace = "Microsoft.Network/applicationGateways"
    metric_name      = "UnhealthyHostCount"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 0
  }

  action {
    action_group_id = azurerm_monitor_action_group.email[0].id
  }
}

resource "azurerm_monitor_metric_alert" "mariadb_cpu" {
  count               = var.alert_email == null ? 0 : 1
  name                = "alert-${var.name_prefix}-mariadb-cpu"
  resource_group_name = var.resource_group_name
  scopes              = [var.mariadb_vm_id]
  description         = "MariaDB VM CPU above 85% for 15 minutes (a burstable VM that runs out of credits slows down)."
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = var.tags

  criteria {
    metric_namespace = "Microsoft.Compute/virtualMachines"
    metric_name      = "Percentage CPU"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 85
  }

  action {
    action_group_id = azurerm_monitor_action_group.email[0].id
  }
}

# --- Budget -------------------------------------------------------------------------
# Emails at 20%, 50% and 80% of the amount, and again if the forecast says the
# month will go over. Free-trial credit is a hard limit anyway, but the mail
# says it early.
resource "azurerm_consumption_budget_subscription" "this" {
  count           = var.alert_email == null || var.budget_amount == null ? 0 : 1
  name            = "budget-${var.name_prefix}"
  subscription_id = "/subscriptions/${var.subscription_id}"
  amount          = var.budget_amount
  time_grain      = "Monthly"

  time_period {
    start_date = coalesce(var.budget_start_date, formatdate("YYYY-MM-01'T'00:00:00'Z'", timestamp()))
  }

  # timestamp() changes on every plan; the start date only matters when the budget is created.
  lifecycle {
    ignore_changes = [time_period]
  }

  dynamic "notification" {
    for_each = [20, 50, 80]
    content {
      enabled        = true
      threshold      = notification.value
      threshold_type = "Actual"
      operator       = "GreaterThan"
      contact_emails = [var.alert_email]
    }
  }

  notification {
    enabled        = true
    threshold      = 100
    threshold_type = "Forecasted"
    operator       = "GreaterThan"
    contact_emails = [var.alert_email]
  }
}
