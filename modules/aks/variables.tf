variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }

variable "dns_suffix" { type = string }
variable "subnet_id" { type = string }
variable "acr_id" { type = string }

variable "vm_size" {
  type    = string
  default = "Standard_B2als_v2"
}

variable "node_count" {
  type    = number
  default = 1
}

# null = the region's default version (1.36 in Malaysia West when checked).
variable "kubernetes_version" {
  type    = string
  default = null
}

variable "authorized_ip_ranges" {
  type        = list(string)
  description = "CIDRs allowed to reach the public API server, e.g. [\"203.0.113.7/32\"]."
}

variable "enable_container_insights" {
  type        = bool
  default     = false
  description = "Turn on the monitoring add-on. A plain bool on purpose: the workspace id is unknown until apply, and Terraform cannot decide count or for_each from an unknown value."
}

variable "log_analytics_workspace_id" {
  type        = string
  default     = null
  description = "If set, turns on the Container Insights add-on (the data collection rule is in the monitoring module)."
}

variable "outbound_type" {
  type        = string
  default     = "loadBalancer"
  description = "loadBalancer = nodes leave through the cluster's own public IP. userDefinedRouting = through the route table on the node subnet (the firewall module)."
}

variable "route_ready" {
  type        = string
  default     = null
  description = "Output of the firewall module. Only used to order creation: the route must exist before the nodes start."
}
