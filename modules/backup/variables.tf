variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }

variable "vm_id" {
  type        = string
  description = "The MariaDB VM to protect."
}

variable "retention_days" {
  type    = number
  default = 7
}
