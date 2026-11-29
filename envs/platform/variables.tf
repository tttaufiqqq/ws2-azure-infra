variable "subscription_id" {
  type        = string
  description = "az account show --query id -o tsv"
}

variable "aks_name" {
  type    = string
  default = "aks-ws2-dev-myw"
}

variable "aks_resource_group" {
  type    = string
  default = "rg-ws2-dev-myw-platform"
}

variable "location" {
  type        = string
  default     = "malaysiawest"
  description = "Only used to build the public address (<label>.<location>.cloudapp.azure.com)."
}

# --- Argo CD ----------------------------------------------------------------
variable "argocd_chart_version" {
  type    = string
  default = "10.20.0"
}

variable "apps_chart_version" {
  type        = string
  default     = "2.0.10"
  description = "argo/argocd-apps: declares the Application that points at the manifests repo."
}

variable "manifests_repo_url" {
  type    = string
  default = "https://github.com/tttaufiqqq/argocd-azure-ws2.git"
}

variable "manifests_revision" {
  type    = string
  default = "main"
}

variable "manifests_path" {
  type    = string
  default = "apps/shelter"
}

variable "app_namespace" {
  type    = string
  default = "shelter"
}

# --- Public address -----------------------------------------------------------
variable "expose" {
  type        = string
  default     = "appgw"
  description = "appgw = internal load balancer behind the Application Gateway (envs/dev); public_lb = the older public load balancer on plain HTTP; none = port-forward only."

  validation {
    condition     = contains(["appgw", "public_lb", "none"], var.expose)
    error_message = "expose must be appgw, public_lb or none."
  }
}

variable "internal_lb_ip" {
  type        = string
  default     = "10.20.0.100"
  description = "Private IP for the internal load balancer. Must equal envs/dev internal_lb_ip, which the gateway uses as its backend."
}

variable "public_dns_label" {
  type        = string
  default     = "ws2-shelter-gi5l"
  description = "Becomes <label>.<location>.cloudapp.azure.com. Must be unique in the region."
}

variable "admin_ip" {
  type        = string
  description = "Your public IPv4 (bare, no /32). The public address answers only to this by default."
}

variable "public_allowed_ips" {
  type        = list(string)
  default     = []
  description = "Extra public IPv4 addresses (bare) allowed to reach the app, e.g. a lecturer for a demo. admin_ip is always allowed."
}
