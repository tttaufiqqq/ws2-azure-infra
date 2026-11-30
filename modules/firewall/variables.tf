variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }

variable "sku_tier" {
  type        = string
  default     = "Standard"
  description = <<-EOT
    Standard (about $1.25 an hour) needs ONE public IP. Basic (about $0.40 an hour) needs TWO,
    because it also needs a management address. A free-trial subscription allows only 3 public
    IPs per region, and the gateway and the cluster use two of them, so only Standard fits unless
    other addresses (for example the NAT gateway's) are freed first.
  EOT

  validation {
    condition     = contains(["Basic", "Standard"], var.sku_tier)
    error_message = "sku_tier must be Basic or Standard."
  }
}

variable "vnet_name" { type = string }
variable "vnet_cidr" { type = string }

variable "aks_subnet_id" { type = string }

variable "aks_cidr" {
  type        = string
  description = "Source range of the AKS node subnet, used in the rules."
}

variable "enable_diagnostics" {
  type    = bool
  default = false
}

variable "log_analytics_workspace_id" {
  type    = string
  default = null
}
