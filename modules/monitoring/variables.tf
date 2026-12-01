variable "name_prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "tags" { type = map(string) }
variable "subscription_id" { type = string }

variable "aks_id" { type = string }
variable "key_vault_id" { type = string }

variable "appgw_id" { type = string }

variable "mariadb_vm_id" { type = string }

variable "retention_days" {
  type    = number
  default = 30
}

variable "daily_quota_gb" {
  type        = number
  default     = 1
  description = "Hard cap on ingestion per day, so a noisy pod cannot eat the credit."
}

variable "alert_email" {
  type        = string
  default     = null
  description = "Where alerts and budget mails go. null = no alerts and no budget."
}

variable "budget_amount" {
  type        = number
  default     = null
  description = "Monthly budget in the billing currency. null = no budget."
}

variable "budget_start_date" {
  type        = string
  default     = null
  description = "First day of a month, e.g. 2026-12-01T00:00:00Z. null = the first day of the current month, taken when the budget is created. Azure rejects a start date before the current month."
}
