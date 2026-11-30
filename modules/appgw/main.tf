###############################################################################
# Edge: Application Gateway WAF_v2 in front of the app.
#
#   browser --443--> [ public IP + <label>.<region>.cloudapp.azure.com ]
#                         |  TLS ends here, certificate read from Key Vault
#                         |  WAF (OWASP 3.2) inspects every request
#                         v
#                    internal load balancer (private IP in the AKS subnet)
#                         v
#                    app pod (plain HTTP inside the VNet)
#
# Port 80 only redirects to 443. The certificate is issued by Key Vault itself
# (the "Self" issuer): it encrypts the traffic but browsers do not trust it,
# because no Azure service issues a publicly trusted certificate for a
# cloudapp.azure.com name. A trusted one needs a domain you own and a
# certificate authority.
###############################################################################

locals {
  fqdn = "${var.domain_label}.${var.location}.cloudapp.azure.com"
  n    = "${var.name_prefix}-agw"

  fe_port_http  = "http"
  fe_port_https = "https"
  fe_ip         = "public"
  pool          = "app"
  settings      = "app-http"
  probe         = "app-up"
  cert          = "tls"
  listener_http = "http"
  listener_tls  = "https"
  redirect      = "http-to-https"
}

resource "azurerm_public_ip" "this" {
  name                = "pip-${local.n}"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = var.domain_label
  tags                = var.tags
}

# The gateway reads its certificate from Key Vault as this identity.
resource "azurerm_user_assigned_identity" "this" {
  name                = "id-${local.n}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_role_assignment" "reads_certificate" {
  scope                = var.key_vault_id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.this.principal_id
}

resource "azurerm_key_vault_certificate" "tls" {
  name         = "tls-${var.domain_label}"
  key_vault_id = var.key_vault_id

  certificate_policy {
    issuer_parameters {
      name = "Self"
    }

    key_properties {
      exportable = true
      key_size   = 2048
      key_type   = "RSA"
      reuse_key  = true
    }

    lifetime_action {
      action {
        action_type = "AutoRenew"
      }
      trigger {
        days_before_expiry = 30
      }
    }

    secret_properties {
      content_type = "application/x-pkcs12"
    }

    x509_certificate_properties {
      subject            = "CN=${local.fqdn}"
      validity_in_months = 12
      key_usage          = ["digitalSignature", "keyEncipherment"]
      extended_key_usage = ["1.3.6.1.5.5.7.3.1"] # server authentication

      subject_alternative_names {
        dns_names = [local.fqdn]
      }
    }
  }

  depends_on = [var.key_vault_ready]
}

# --- WAF policy ---------------------------------------------------------------
resource "azurerm_web_application_firewall_policy" "this" {
  name                = "waf-${local.n}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  policy_settings {
    enabled                     = true
    mode                        = var.waf_mode
    request_body_check          = true
    max_request_body_size_in_kb = 128
    file_upload_limit_in_mb     = 100 # the report form takes up to five 5 MB photos
  }

  managed_rules {
    managed_rule_set {
      type    = "OWASP"
      version = "3.2"
    }

    # False positive found by testing in a real browser (test E10): Laravel's session
    # and XSRF cookies are long random strings, and rule 942450 ("SQL hex encoding")
    # blocks any request whose cookie happens to contain something like 0xab3.
    # The exclusion is narrow: one rule, two named cookies. Everything else, including
    # 942450 on query strings and form fields, still applies.
    dynamic "exclusion" {
      for_each = toset(var.waf_cookie_exclusions)
      content {
        match_variable          = "RequestCookieNames"
        selector                = exclusion.value
        selector_match_operator = "Equals"

        excluded_rule_set {
          type    = "OWASP"
          version = "3.2"

          rule_group {
            rule_group_name = "REQUEST-942-APPLICATION-ATTACK-SQLI"
            excluded_rules  = ["942450"]
          }
        }
      }
    }
  }

  # Only the listed client IPs get through; everyone else is blocked at the edge.
  dynamic "custom_rules" {
    for_each = length(var.allowed_client_ips) > 0 ? [1] : []
    content {
      name      = "BlockOutsideAllowList"
      priority  = 1
      rule_type = "MatchRule"
      action    = "Block"

      match_conditions {
        operator           = "IPMatch"
        negation_condition = true
        match_values       = var.allowed_client_ips

        match_variables {
          variable_name = "RemoteAddr"
        }
      }
    }
  }
}

# --- The gateway ----------------------------------------------------------------
resource "azurerm_application_gateway" "this" {
  name                = "agw-${var.name_prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  firewall_policy_id  = azurerm_web_application_firewall_policy.this.id
  tags                = var.tags

  sku {
    name = "WAF_v2"
    tier = "WAF_v2"
  }

  autoscale_configuration {
    min_capacity = var.min_capacity
    max_capacity = var.max_capacity
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.this.id]
  }

  # TLS 1.2 or newer only.
  ssl_policy {
    policy_type = "Predefined"
    policy_name = "AppGwSslPolicy20220101"
  }

  gateway_ip_configuration {
    name      = "gateway-ip"
    subnet_id = var.subnet_id
  }

  frontend_ip_configuration {
    name                 = local.fe_ip
    public_ip_address_id = azurerm_public_ip.this.id
  }

  frontend_port {
    name = local.fe_port_http
    port = 80
  }

  frontend_port {
    name = local.fe_port_https
    port = 443
  }

  # Versionless id: the gateway picks up a renewed certificate by itself.
  ssl_certificate {
    name                = local.cert
    key_vault_secret_id = azurerm_key_vault_certificate.tls.versionless_secret_id
  }

  backend_address_pool {
    name         = local.pool
    ip_addresses = [var.backend_ip]
  }

  probe {
    name                                      = local.probe
    protocol                                  = "Http"
    host                                      = local.fqdn
    path                                      = "/up"
    interval                                  = 30
    timeout                                   = 30
    unhealthy_threshold                       = 3
    pick_host_name_from_backend_http_settings = false

    match {
      status_code = ["200-399"]
    }
  }

  backend_http_settings {
    name                  = local.settings
    protocol              = "Http"
    port                  = 80
    cookie_based_affinity = "Disabled"
    request_timeout       = 70 # nginx waits up to 70 s for PHP
    probe_name            = local.probe
    # No host_name override: the app sees the host the browser used.
  }

  http_listener {
    name                           = local.listener_tls
    frontend_ip_configuration_name = local.fe_ip
    frontend_port_name             = local.fe_port_https
    protocol                       = "Https"
    ssl_certificate_name           = local.cert
  }

  http_listener {
    name                           = local.listener_http
    frontend_ip_configuration_name = local.fe_ip
    frontend_port_name             = local.fe_port_http
    protocol                       = "Http"
  }

  redirect_configuration {
    name                 = local.redirect
    redirect_type        = "Permanent"
    target_listener_name = local.listener_tls
    include_path         = true
    include_query_string = true
  }

  request_routing_rule {
    name                       = "to-app"
    priority                   = 100
    rule_type                  = "Basic"
    http_listener_name         = local.listener_tls
    backend_address_pool_name  = local.pool
    backend_http_settings_name = local.settings
  }

  request_routing_rule {
    name                        = "http-redirect"
    priority                    = 200
    rule_type                   = "Basic"
    http_listener_name          = local.listener_http
    redirect_configuration_name = local.redirect
  }

  depends_on = [azurerm_role_assignment.reads_certificate]
}

resource "azurerm_monitor_diagnostic_setting" "this" {
  count                      = var.enable_diagnostics ? 1 : 0
  name                       = "to-log-analytics"
  target_resource_id         = azurerm_application_gateway.this.id
  log_analytics_workspace_id = var.log_analytics_workspace_id

  enabled_log {
    category = "ApplicationGatewayAccessLog"
  }
  enabled_log {
    category = "ApplicationGatewayFirewallLog"
  }
  enabled_metric {
    category = "AllMetrics"
  }
}
