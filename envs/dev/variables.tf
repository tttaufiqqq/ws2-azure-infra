variable "subscription_id" {
  type        = string
  description = "az account show --query id -o tsv"
}

variable "admin_ip" {
  type        = string
  description = "Your public IPv4 (bare, no /32). Allowed to reach the AKS API server and Key Vault."
}

variable "ssh_public_key" {
  type        = string
  description = "Contents of your ~/.ssh/id_ed25519.pub (used for the MariaDB VM)."
}

variable "location" {
  type    = string
  default = "malaysiawest"
}

variable "region_code" {
  type    = string
  default = "myw"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "vm_size" {
  type        = string
  default     = "Standard_B2als_v2"
  description = "Used for BOTH the AKS node and the MariaDB VM: 2 + 2 = the 4-vCPU free-trial quota."
}

variable "postgres_sku" {
  type    = string
  default = "B_Standard_B1ms"
}

variable "mysql_sku" {
  type    = string
  default = "B_Standard_B1ms"
}

variable "enable_nat_gateway" {
  type    = bool
  default = true
}

# --- Payment gateway (ToyyibPay, sandbox only) ----------------------------------
# Put these in terraform.tfvars (git-ignored) or in TF_VAR_toyyibpay_key and
# TF_VAR_toyyibpay_category. Terraform stores them in Key Vault, so a rebuild
# needs no manual step. The app only ever talks to dev.toyyibpay.com, so use the
# sandbox credentials from the ToyyibPay dev account.
variable "toyyibpay_key" {
  type        = string
  sensitive   = true
  description = "ToyyibPay (sandbox) user secret key."

  validation {
    condition     = length(var.toyyibpay_key) > 0
    error_message = "toyyibpay_key must not be empty."
  }
}

variable "toyyibpay_category" {
  type        = string
  sensitive   = true
  description = "ToyyibPay (sandbox) category code."

  validation {
    condition     = length(var.toyyibpay_category) > 0
    error_message = "toyyibpay_category must not be empty."
  }
}

variable "extra_tags" {
  type    = map(string)
  default = {}
}

# --- Edge (Application Gateway WAF_v2) -----------------------------------------
variable "app_domain_label" {
  type        = string
  default     = null
  description = "DNS label of the public address (<label>.<region>.cloudapp.azure.com). null = ws2-shelter-<random suffix>."
}

variable "internal_lb_ip" {
  type        = string
  default     = "10.20.0.100"
  description = "Fixed private IP of the app's internal load balancer, inside the AKS subnet (10.20.0.0/22). The platform root creates the Service with this IP."
}

variable "public_allowed_ips" {
  type        = list(string)
  default     = []
  description = "Extra public IPv4 addresses (bare) the WAF lets through, besides admin_ip. Empty list plus allow_everyone = false keeps it to admin_ip only."
}

variable "allow_everyone" {
  type        = bool
  default     = false
  description = "true removes the client IP allow-list so anyone can reach the site (the WAF rules still apply)."
}

variable "waf_mode" {
  type    = string
  default = "Prevention"
}

# --- Monitoring and budget --------------------------------------------------------
variable "alert_email" {
  type        = string
  default     = null
  description = "Email for alerts and budget warnings. null = the workspace and logs are created, but no alerts or budget."
}

variable "budget_amount" {
  type        = number
  default     = null
  description = "Monthly budget (billing currency) for the budget alert. null = no budget."
}

variable "firewall_sku" {
  type        = string
  default     = "Standard"
  description = "Standard needs 1 public IP (about $1.25 an hour); Basic needs 2 (about $0.40). The free trial allows 3 per region in total, so Basic only fits with the NAT gateway off AND the cluster already on user-defined routing."
}

variable "enable_private_endpoints" {
  type        = bool
  default     = false
  description = <<-EOT
    Private endpoints for Key Vault, Blob Storage and the registry. Also: the registry becomes
    Premium (about $1.67 a day) with its firewall default-deny, and the AKS subnet is removed
    from the Key Vault and Storage firewalls, so the app only works if its traffic really uses
    the private path. The GitHub-hosted image workflow cannot reach a restricted registry.
  EOT
}

variable "enable_firewall" {
  type        = bool
  default     = true
  description = "Force the cluster's outbound traffic through Azure Firewall (Basic, about $0.40 an hour). false = nodes use the cluster's own public IP."
}

variable "enable_hardening" {
  type        = bool
  default     = true
  description = "Assign the Azure Policy rules (and, with enable_defender, the Defender plans)."
}

variable "enable_defender" {
  type        = bool
  default     = true
  description = "Microsoft Defender for Containers, Key Vault and Servers. Billed per resource; set false if the subscription refuses it."
}

variable "ci_principal_id" {
  type        = string
  default     = null
  description = "Principal id of the GitHub Actions identity (bootstrap output ci_principal_id). Gets AcrPush on the registry. null = none."
}
