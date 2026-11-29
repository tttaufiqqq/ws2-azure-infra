variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }

variable "vnet_cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "enable_nat_gateway" {
  type        = bool
  default     = true
  description = "Outbound internet for the VM subnet (needed to apt install MariaDB). Billed hourly."
}
