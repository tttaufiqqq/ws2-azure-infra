variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }

variable "oidc_issuer_url" { type = string }
variable "key_vault_id" { type = string }

variable "namespace" {
  type    = string
  default = "shelter"
}

variable "service_account" {
  type    = string
  default = "shelter-app"
}
