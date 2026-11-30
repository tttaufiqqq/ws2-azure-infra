variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }

variable "vnet_id" { type = string }

variable "subnet_id" {
  type        = string
  description = "Subnet that holds the endpoints' network interfaces (snet-pe)."
}

variable "target_ids" {
  type        = map(string)
  description = "Resource IDs to put endpoints on. Keys must be exactly: key_vault, storage_blob, registry."

  validation {
    condition     = toset(keys(var.target_ids)) == toset(["key_vault", "storage_blob", "registry"])
    error_message = "target_ids needs exactly the keys key_vault, storage_blob and registry."
  }
}
