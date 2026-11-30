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
