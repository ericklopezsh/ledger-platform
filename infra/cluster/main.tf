# Who is running Terraform: their object ID gets the cluster admin role below.
data "azurerm_client_config" "current" {}

# --- Read the ACR from the shared layer's state, instead of copying its ID ---
# Lower layers never read upper ones: the cluster depends on shared, not the
# other way round. Unlike a backend block, this data source can use variables.

data "terraform_remote_state" "shared" {
  backend = "azurerm"
  config = {
    resource_group_name  = var.tfstate_resource_group
    storage_account_name = var.tfstate_storage_account
    container_name       = "tfstate"
    key                  = "shared.tfstate"
    use_azuread_auth     = true
  }
}

resource "azurerm_resource_group" "this" {
  name     = "rg-ledger-aks"
  location = var.location
  tags     = var.tags
}

# --- Network: 10.110.0.0/16 is the range reserved for AKS in the address plan ---
# CNI Overlay: nodes take IPs from snet-nodes, pods take IPs from pod_cidr (overlay),
# so a /24 is plenty. No subnet NSG: AKS puts its own NSG on the node NICs and
# manages its rules when you create LoadBalancer services.

module "vnet" {
  source              = "../modules/vnet"
  name                = "vnet-aks"
  resource_group_name = azurerm_resource_group.this.name
  location            = var.location
  address_space       = ["10.110.0.0/16"]
  subnets = {
    nodes = { address_prefix = "10.110.1.0/24", nsg = false }
  }
  tags = var.tags
}

resource "azurerm_kubernetes_cluster" "this" {
  name                = "aks-ledger"
  location            = var.location
  resource_group_name = azurerm_resource_group.this.name
  dns_prefix          = "aks-ledger"

  # Where AKS puts the VMSS, load balancer, public IP, NSG and kubelet identity.
  # Owned by AKS: don't touch it by hand, it goes away with the cluster.
  node_resource_group = "rg-ledger-aks-nodes"

  # Free tier: control plane at no cost, no uptime SLA.
  sku_tier = "Free"

  default_node_pool {
    name           = "system"
    vm_size        = var.node_vm_size
    node_count     = var.node_count
    vnet_subnet_id = module.vnet.subnet_ids["nodes"]
    os_sku         = "AzureLinux"

    upgrade_settings {
      max_surge = "10%"
    }
  }

  # Manual: the node pool above is ours (size, count). "Auto" would be Node Auto
  # Provisioning (Karpenter): AKS picks VM sizes per pending pod. Not for a 4 vCPU quota.
  node_provisioning_profile {
    mode = "Manual"
  }

  # Control plane identity: manages Azure resources for the cluster
  # (load balancer, public IPs, joining nodes to the subnet).
  # AKS also creates a second one, the kubelet identity, used by nodes to pull images.
  identity {
    type = "SystemAssigned"
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    pod_cidr            = "10.244.0.0/16"
    service_cidr        = "10.0.0.0/16" # must not overlap any VNet we route to
    dns_service_ip      = "10.0.0.10"   # inside service_cidr: the IP of CoreDNS
    load_balancer_sku   = "standard"
    outbound_type       = "loadBalancer"
  }

  # Authentication with Entra ID, authorization with Azure RBAC.
  # No local accounts: no client certificate that works forever for anyone who has it.
  local_account_disabled = true
  azure_active_directory_role_based_access_control {
    tenant_id          = data.azurerm_client_config.current.tenant_id
    azure_rbac_enabled = true
  }

  tags = var.tags
}

# --- Role assignments: who can do what ---

# 1. Nodes (kubelet identity) can pull from the ACR. Without it: ImagePullBackOff, 401.
resource "azurerm_role_assignment" "kubelet_acr_pull" {
  scope                            = data.terraform_remote_state.shared.outputs.acr_id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
  skip_service_principal_aad_check = true
}

# 2. The control plane identity can manage the node subnet (BYO VNet).
#    `az aks create` does this for you; with Terraform you do it yourself.
resource "azurerm_role_assignment" "cluster_network" {
  scope                            = module.vnet.subnet_ids["nodes"]
  role_definition_name             = "Network Contributor"
  principal_id                     = azurerm_kubernetes_cluster.this.identity[0].principal_id
  skip_service_principal_aad_check = true
}

# 3. Me: cluster admin through Azure RBAC. Being subscription Owner is not enough
#    to read pods: Owner covers the Azure resource, not the Kubernetes API.
resource "azurerm_role_assignment" "me_cluster_admin" {
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = data.azurerm_client_config.current.object_id
}
