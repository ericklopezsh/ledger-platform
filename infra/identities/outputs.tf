output "client_ids" {
  description = "Go to GitHub repository variables AZURE_CLIENT_ID_<NAME> (not secrets: an ID is not a credential)"
  value       = { for k, i in azurerm_user_assigned_identity.this : k => i.client_id }
}

output "principal_ids" {
  description = "Object IDs read by shared and cluster to assign roles on their own resources"
  value       = { for k, i in azurerm_user_assigned_identity.this : k => i.principal_id }
}

output "github_variables_command" {
  description = "Paste into a shell with gh authenticated to set the repository variables"
  value = join("\n", concat(
    [for k, i in azurerm_user_assigned_identity.this :
    "gh variable set AZURE_CLIENT_ID_${upper(replace(k, "-", "_"))} -b ${i.client_id} -R ${var.github_owner}/${var.github_repo}"],
    [
      "gh variable set AZURE_TENANT_ID -b ${data.azurerm_subscription.current.tenant_id} -R ${var.github_owner}/${var.github_repo}",
      "gh variable set AZURE_SUBSCRIPTION_ID -b ${data.azurerm_subscription.current.subscription_id} -R ${var.github_owner}/${var.github_repo}",
      "gh variable set TFSTATE_STORAGE_ACCOUNT -b ${var.tfstate_storage_account} -R ${var.github_owner}/${var.github_repo}",
    ]
  ))
}
