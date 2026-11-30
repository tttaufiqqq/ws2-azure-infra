variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }

variable "subnet_id" {
  type        = string
  description = "Dedicated gateway subnet (nothing else may live in it)."
}

variable "backend_ip" {
  type        = string
  description = "Private IP of the app's internal load balancer in the AKS subnet."
}

variable "domain_label" {
  type        = string
  description = "Becomes <label>.<location>.cloudapp.azure.com, the name on the certificate. Unique in the region."
}

variable "key_vault_id" { type = string }

variable "key_vault_ready" {
  type        = string
  description = "Output of the keyvault module: role assignments have propagated."
}

variable "allowed_client_ips" {
  type        = list(string)
  default     = []
  description = "Public IPv4 addresses (bare or CIDR) allowed through the WAF. Empty = open to everyone."
}

variable "waf_mode" {
  type        = string
  default     = "Prevention"
  description = "Prevention blocks matching requests; Detection only logs them."

  validation {
    condition     = contains(["Prevention", "Detection"], var.waf_mode)
    error_message = "waf_mode must be Prevention or Detection."
  }
}

variable "min_capacity" {
  type    = number
  default = 1
}

variable "max_capacity" {
  type    = number
  default = 2
}

variable "enable_diagnostics" {
  type        = bool
  default     = false
  description = "Send logs to log_analytics_workspace_id. A bool because the workspace id is unknown until apply."
}

variable "log_analytics_workspace_id" {
  type        = string
  default     = null
  description = "If set, access and WAF logs go here."
}

variable "waf_cookie_exclusions" {
  type        = list(string)
  default     = ["laravel_session", "XSRF-TOKEN"]
  description = "Cookie names excluded from WAF rule 942450 (SQL hex encoding), which fires on random-looking cookie values. See test E10."
}
