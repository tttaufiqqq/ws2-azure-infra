variable "subscription_id" {
  type        = string
  description = "Azure subscription ID (az account show --query id -o tsv)."
}

variable "location" {
  type    = string
  default = "malaysiawest"
}

variable "region_code" {
  type    = string
  default = "myw"
}

variable "project" {
  type    = string
  default = "ws2"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "tags" {
  type = map(string)
  default = {
    project     = "ws2"
    environment = "dev"
    managed_by  = "terraform"
    purpose     = "learning"
  }
}

variable "github_repository" {
  type        = string
  default     = "tttaufiqqq/ws2-azure-infra"
  description = "owner/name of the GitHub repository whose workflows may sign in to Azure. null = no CI identity."
}
