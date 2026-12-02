output "cluster_name" {
  value = azurerm_kubernetes_cluster.this.name
}

output "resource_group" {
  value = azurerm_resource_group.this.name
}

output "node_resource_group" {
  description = "Created and owned by AKS: VMSS, load balancer, public IP, NSG, kubelet identity"
  value       = azurerm_kubernetes_cluster.this.node_resource_group
}

output "kubelet_object_id" {
  description = "Identity the nodes use to pull images (it has AcrPull on the ACR)"
  value       = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
}

output "cluster_identity_principal_id" {
  description = "Control plane identity (it has Network Contributor on snet-nodes)"
  value       = azurerm_kubernetes_cluster.this.identity[0].principal_id
}

output "get_credentials_command" {
  value = "az aks get-credentials -g ${azurerm_resource_group.this.name} -n ${azurerm_kubernetes_cluster.this.name} --overwrite-existing && kubelogin convert-kubeconfig -l azurecli"
}

output "oidc_issuer_url" {
  description = "Trusted by the workload federated credentials. New URL with every cluster."
  value       = azurerm_kubernetes_cluster.this.oidc_issuer_url
}

output "cluster_id" {
  value = azurerm_kubernetes_cluster.this.id
}
