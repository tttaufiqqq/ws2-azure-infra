variable "name" {
  type        = string
  description = "Globally unique, 5-50 lowercase alphanumerics."
}
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }

variable "sku" {
  type    = string
  default = "Basic"

  validation {
    condition     = contains(["Basic", "Standard", "Premium"], var.sku)
    error_message = "sku must be Basic, Standard or Premium."
  }
}

variable "restrict_public_access" {
  type        = bool
  default     = false
  description = "Deny everything except allowed_ip_ranges at the registry's firewall. Needs sku = Premium."
}

variable "allowed_ip_ranges" {
  type        = list(string)
  default     = []
  description = "CIDRs allowed through the registry firewall, for example [\"203.0.113.7/32\"]."
}
