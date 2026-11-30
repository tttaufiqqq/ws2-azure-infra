variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }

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
