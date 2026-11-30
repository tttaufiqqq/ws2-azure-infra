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

variable "github_subject_prefix" {
  type        = string
  default     = null
  description = <<-EOT
    How GitHub starts the "subject" of its tokens. null = the classic form,
    repo:<owner>/<name>. Newer accounts and repositories use the immutable form,
    repo:<owner>@<owner id>/<name>@<repo id>, which a renamed or re-created
    repository cannot imitate. Check which one yours uses with:
      gh api repos/<owner>/<name>/actions/oidc/customization/sub
    and copy sub_claim_prefix. A wrong value fails the login with AADSTS700213.
  EOT
}

variable "github_repository" {
  type        = string
  default     = "tttaufiqqq/ws2-azure-infra"
  description = "owner/name of the GitHub repository whose workflows may sign in to Azure. null = no CI identity."
}
