output "acr_name" {
  value = azurerm_container_registry.this.name
}

output "login_server" {
  description = "Prefix for every image name: <login_server>/<repository>:<tag>"
  value       = azurerm_container_registry.this.login_server
}

output "acr_id" {
  description = "Scope for role assignments (AcrPull for the AKS kubelet identity, AcrPush for CI)"
  value       = azurerm_container_registry.this.id
}

output "login_command" {
  value = "az acr login -n ${azurerm_container_registry.this.name}"
}

output "manifests_command" {
  description = "Digests and their tags in ledger-api: one digest can carry several tags"
  value       = "az acr manifest list-metadata -r ${azurerm_container_registry.this.name} -n ledger-api --query \"[].{digest:digest, tags:tags}\" -o json"
}

output "key_vault_id" {
  value = azurerm_key_vault.this.id
}

output "key_vault_name" {
  value = azurerm_key_vault.this.name
}

output "key_vault_uri" {
  value = azurerm_key_vault.this.vault_uri
}

output "tenant_id" {
  value = data.azurerm_client_config.current.tenant_id
}

output "workload_identities" {
  description = "name => {client_id, principal_id, id}. The cluster layer adds the federated credentials."
  value = { for k, i in azurerm_user_assigned_identity.workload : k => {
    client_id    = i.client_id
    principal_id = i.principal_id
    id           = i.id
  } }
}

output "secret_set_command" {
  description = "Create the app secret by hand (needs membership in the admin group)"
  value       = "az keyvault secret set --vault-name ${azurerm_key_vault.this.name} -n ledger-signing-key --value \"$(openssl rand -hex 32)\" -o none"
}

output "github_variables" {
  description = "Repository variables read by cd.yml and platform.yml (stable: shared survives every cluster)"
  value = {
    ACR_NAME             = azurerm_container_registry.this.name
    KEY_VAULT_NAME       = azurerm_key_vault.this.name
    LEDGER_API_CLIENT_ID = azurerm_user_assigned_identity.workload["ledger-api"].client_id
    KYVERNO_CLIENT_ID    = azurerm_user_assigned_identity.workload["kyverno"].client_id
  }
}
