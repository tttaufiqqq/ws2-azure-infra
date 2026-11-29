variable "name" {
  type        = string
  description = "Globally unique, 3-24 chars."
}
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }

variable "tenant_id" { type = string }
variable "admin_object_id" { type = string }

variable "allowed_subnet_ids" {
  type        = list(string)
  default     = []
  description = "Subnets allowed through the vault firewall. Each needs the Microsoft.KeyVault service endpoint."
}

variable "allowed_ip_cidrs" {
  type        = list(string)
  description = "Key Vault firewall accepts single IPs or CIDRs; /32 is not accepted, use the bare IP."
}
