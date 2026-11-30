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
  description = "Node size. Trial quota is 4 vCPU and there is no B-series: F2als_v7 = 2 vCPU, 4 GiB."
  type        = string
  default     = "Standard_F2als_v7"
}

variable "node_count" {
  description = "Nodes in the system pool. 1 to stay inside the 4 vCPU quota (and to leave room for a surge node on upgrade)."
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
