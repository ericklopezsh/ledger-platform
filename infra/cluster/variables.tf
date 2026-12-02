variable "tfstate_storage_account" {
  description = "Storage account holding the state (from infra/backend.hcl). Used to read the shared layer's outputs."
  type        = string
}

variable "tfstate_resource_group" {
  type    = string
  default = "rg-ledger-tfstate"
}

variable "location" {
  description = "Azure region. Same as the shared layer (ACR)."
  type        = string
  default     = "eastus2"
}

variable "node_vm_size" {
  description = "Node size. Trial quota is 4 vCPU: F4als_v7 = 4 vCPU, 8 GiB, the whole quota (ADR 0006)."
  type        = string
  default     = "Standard_F4als_v7"
}

variable "node_count" {
  description = "Nodes in the system pool. 1: an F4als_v7 already uses the whole 4 vCPU quota."
  type        = number
  default     = 1
}

variable "tags" {
  description = "Tags applied to every resource we create. AKS copies them to the node resource group too."
  type        = map(string)
  default = {
    project    = "ledger"
    layer      = "cluster"
    managed-by = "terraform"
  }
}

variable "admin_group_object_id" {
  description = "Entra group ledger-aks-admins: humans with cluster admin through Azure RBAC"
  type        = string
}

variable "app_namespaces" {
  description = "Namespaces where id-cd-deploy can write and the api ServiceAccount is federated"
  type        = list(string)
  default     = ["ledger-dev", "ledger-prod"]
}
