variable "location" { type = string }

variable "resource_group_ids" {
  type        = map(string)
  description = "Name => id of the resource groups the policies apply to. Keys must be known at plan time (use fixed names)."
}

variable "enable_defender" {
  type        = bool
  default     = true
  description = "Turn on Defender for Containers, Key Vault and Servers (P1) for the subscription."
}
