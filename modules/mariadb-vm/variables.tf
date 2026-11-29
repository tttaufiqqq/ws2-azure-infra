variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }

variable "subnet_id" { type = string }

variable "vm_size" {
  type    = string
  default = "Standard_B2als_v2"
}

variable "admin_username" {
  type    = string
  default = "azureadmin"
}

variable "ssh_public_key" { type = string }

variable "database_name" {
  type    = string
  default = "booking"
}

variable "app_user" {
  type    = string
  default = "booking_app"
}

variable "app_password" {
  type      = string
  sensitive = true
}

# Which client addresses the DB user may connect from (AKS node subnet).
variable "allowed_host_pattern" {
  type    = string
  default = "10.20.%"
}
