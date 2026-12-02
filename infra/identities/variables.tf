variable "github_owner" {
  description = "GitHub user or org that owns the repo. Part of every OIDC subject: repo:<owner>/<repo>:..."
  type        = string
}

variable "github_repo" {
  type    = string
  default = "ledger-platform"
}

# GitHub puts immutable numeric IDs in the token subject:
#   repo:<owner>@<owner_id>/<repo>@<repo_id>:ref:refs/heads/main
# so a renamed or re-created repository with the same name inherits no trust.
#   gh api repos/<owner>/<repo> --jq '.owner.id, .id'
variable "github_owner_id" {
  description = "Numeric ID of the repository owner"
  type        = number
}

variable "github_repo_id" {
  description = "Numeric ID of the repository"
  type        = number
}

variable "tfstate_storage_account" {
  description = "Storage account holding the state (from infra/backend.hcl). Scope of the Blob Data roles."
  type        = string
}

variable "tfstate_resource_group" {
  type    = string
  default = "rg-ledger-tfstate"
}

variable "location" {
  description = "Azure region. Same region for every layer."
  type        = string
  default     = "eastus2"
}

variable "tags" {
  description = "Tags applied to every resource. Tags are not inherited from the resource group."
  type        = map(string)
  default = {
    project    = "ledger"
    layer      = "identities"
    managed-by = "terraform"
  }
}
