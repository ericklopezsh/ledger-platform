data "azurerm_subscription" "current" {}

# The state account was created by bootstrap.sh, not by Terraform: read it, don't own it.
data "azurerm_storage_account" "tfstate" {
  name                = var.tfstate_storage_account
  resource_group_name = var.tfstate_resource_group
}

locals {
  # GitHub sends this in the token's `sub` claim. It must match the federated
  # credential EXACTLY, or Entra answers AADSTS700213. A job that declares
  # `environment:` sends the environment subject, not the branch one.
  repo = "repo:${var.github_owner}@${var.github_owner_id}/${var.github_repo}@${var.github_repo_id}"

  # One identity per pipeline job, and the subjects each one trusts.
  identities = {
    tf-plan = {
      pull_request = "${local.repo}:pull_request"        # plan on PRs (forks get only this)
      main         = "${local.repo}:ref:refs/heads/main" # daily drift job
    }
    tf-apply = {
      prod = "${local.repo}:environment:prod" # apply only after the prod approval gate
    }
    ci-push = {
      main = "${local.repo}:ref:refs/heads/main" # push + sign only from main, never from PRs
    }
    cd-deploy = {
      dev  = "${local.repo}:environment:dev"
      prod = "${local.repo}:environment:prod"
    }
    platform = {
      prod = "${local.repo}:environment:prod"
    }
  }

  # Flatten to one entry per federated credential: "tf-plan-main" => {...}
  federated = merge([
    for id, subjects in local.identities : {
      for name, subject in subjects : "${id}-${name}" => { identity = id, name = name, subject = subject }
    }
  ]...)

  # Roles id-tf-apply may hand out. Built-in role definition IDs are the same in every tenant.
  # Anything else (Owner, User Access Administrator...) is refused by the condition below,
  # so the apply identity can't escalate itself or anyone else.
  assignable_roles = {
    "AcrPull"                                     = "7f951dda-4ed3-4680-a7ca-43fe172d538d"
    "AcrPush"                                     = "8311e382-0749-4cb8-b61a-304f252e45ec"
    "Key Vault Secrets User"                      = "4633458b-17de-408a-b874-0445c86b69e6"
    "Key Vault Secrets Officer"                   = "b86a8fe4-44ce-4948-aee5-eccb2c155cd7"
    "Network Contributor"                         = "4d97b98b-1d4f-4787-a291-c67834d212e7"
    "Azure Kubernetes Service RBAC Writer"        = "a7ffa36f-339b-4b5c-8bdf-e2c188b2c0eb"
    "Azure Kubernetes Service RBAC Cluster Admin" = "b1ff04bb-8a4e-4dc4-8eb5-8693973ce19b"
    "Azure Kubernetes Service Cluster User Role"  = "4abbcc35-e782-43d8-92c5-2d3f1bd2253f"
  }
  role_guids = join(", ", values(local.assignable_roles))
}

resource "azurerm_resource_group" "this" {
  name     = "rg-ledger-identities"
  location = var.location
  tags     = var.tags
}

# --- Identities: user-assigned, so they survive any resource they're used on ---

resource "azurerm_user_assigned_identity" "this" {
  for_each            = local.identities
  name                = "id-${each.key}"
  resource_group_name = azurerm_resource_group.this.name
  location            = var.location
  tags                = var.tags
}

# --- Federated credentials: "trust tokens from GitHub with this exact subject" ---
# No secret is created. GitHub signs a short-lived JWT, Entra checks issuer +
# subject + audience against this record and returns an access token.

resource "azurerm_federated_identity_credential" "this" {
  for_each                  = local.federated
  name                      = "github-${each.value.name}"
  user_assigned_identity_id = azurerm_user_assigned_identity.this[each.value.identity].id
  issuer                    = "https://token.actions.githubusercontent.com"
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = each.value.subject
}

# --- Roles scoped to the subscription and the state account ---
# Roles on resources of upper layers (AcrPush on the ACR, namespace roles on
# the cluster) are assigned in those layers, reading principal IDs from here.

# id-tf-plan: read everything, write nothing. Plans run with -lock=false,
# because taking the blob lease is a write.
resource "azurerm_role_assignment" "plan_reader" {
  scope                = data.azurerm_subscription.current.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.this["tf-plan"].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "plan_state_reader" {
  scope                = data.azurerm_storage_account.tfstate.id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = azurerm_user_assigned_identity.this["tf-plan"].principal_id
  principal_type       = "ServicePrincipal"
}

# id-tf-apply: create resources (Contributor can't assign roles)...
resource "azurerm_role_assignment" "apply_contributor" {
  scope                = data.azurerm_subscription.current.id
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.this["tf-apply"].principal_id
  principal_type       = "ServicePrincipal"
}

# ...plus assign roles, but ONLY the ones in local.assignable_roles (ABAC condition).
# Shape from Microsoft's "constrain role assignments" docs: allow the write/delete
# action only when the role definition is in the list.
resource "azurerm_role_assignment" "apply_rbac_admin" {
  scope                = data.azurerm_subscription.current.id
  role_definition_name = "Role Based Access Control Administrator"
  principal_id         = azurerm_user_assigned_identity.this["tf-apply"].principal_id
  principal_type       = "ServicePrincipal"
  condition_version    = "2.0"
  condition            = <<-EOT
    (
     (
      !(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})
     )
     OR
     (
      @Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.role_guids}}
     )
    )
    AND
    (
     (
      !(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})
     )
     OR
     (
      @Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {${local.role_guids}}
     )
    )
  EOT
}

resource "azurerm_role_assignment" "apply_state_writer" {
  scope                = data.azurerm_storage_account.tfstate.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.this["tf-apply"].principal_id
  principal_type       = "ServicePrincipal"
}
