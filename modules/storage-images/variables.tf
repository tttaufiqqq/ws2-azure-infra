variable "name" {
  type        = string
  description = "Globally unique, 3-24 lowercase letters and digits."
}
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }

variable "container_name" {
  type    = string
  default = "shelter-images"
}

variable "writer_principal_id" {
  type        = string
  description = "Object ID of the identity the app runs as (Workload Identity)."
}

variable "reader_principal_ids" {
  type        = list(string)
  default     = []
  description = "Object IDs allowed to read blobs, e.g. the person running Terraform."
}

variable "allowed_subnet_ids" {
  type        = list(string)
  default     = []
  description = "Subnets that may reach the account. Each needs the Microsoft.Storage service endpoint."
}

variable "allowed_ip_addresses" {
  type        = list(string)
  default     = []
  description = "Single public IPv4 addresses (bare, no /32) that may reach the account."
}
