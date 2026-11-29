variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }

variable "subnet_id" { type = string }
variable "private_dns_zone_id" { type = string }

variable "dns_links_ready" {
  type    = any
  default = null
}

variable "databases" {
  type    = list(string)
  default = ["users"]
}

variable "admin_login" {
  type    = string
  default = "ws2admin"
}

variable "admin_password" {
  type      = string
  sensitive = true
}

variable "pg_version" {
  type    = string
  default = "16"
}

variable "sku_name" {
  type    = string
  default = "B_Standard_B1ms"
}

variable "storage_mb" {
  type    = number
  default = 32768
}
