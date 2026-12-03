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

# Principal IDs of the GitHub identities: CD and platform get Kubernetes roles below.
data "terraform_remote_state" "identities" {
  backend = "azurerm"
  config = {
    resource_group_name  = var.tfstate_resource_group
    storage_account_name = var.tfstate_storage_account
    container_name       = "tfstate"
    key                  = "identities.tfstate"
    use_azuread_auth     = true
  }
}

locals {
  shared     = data.terraform_remote_state.shared.outputs
  identities = data.terraform_remote_state.identities.outputs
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

# Accepted risk (docs/security.md): public API server. GitHub-hosted runners have no fixed
# IPs, so authorized IP ranges or a private cluster would need self-hosted runners.
#trivy:ignore:AZU-0041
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

    # No in-place upgrades (ADR 0006): the cluster is recreated every session, and
    # the 4 vCPU quota has no room for a surge node anyway.
    upgrade_settings {
      max_surge = "10%"
    }
  }

  # OIDC issuer: AKS publishes a discovery document Entra can trust. Workload Identity:
  # a webhook injects a projected ServiceAccount token into pods that ask for it, which
  # they exchange for an Entra token. Together: pods reach Key Vault with no secret.
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  # Secrets Store CSI driver + Azure provider: mounts Key Vault secrets as files.
  key_vault_secrets_provider {
    secret_rotation_enabled = true
  }

  # Managed NGINX ingress (app routing add-on), namespace app-routing-system.
  # No DNS zone: the ingress answers on the load balancer's public IP.
  web_app_routing {
    dns_zone_ids = []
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
    network_data_plane  = "cilium" # eBPF dataplane instead of iptables
    network_policy      = "cilium" # NetworkPolicy enforced by Cilium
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
  scope                            = local.shared.acr_id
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

# 3. Humans: cluster admin through the Entra group, not "whoever runs terraform"
#    (in CI that is id-tf-apply). Subscription Owner is not enough to read pods:
#    Owner covers the Azure resource, not the Kubernetes API.
resource "azurerm_role_assignment" "admins_cluster_admin" {
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = var.admin_group_object_id
  principal_type       = "Group"
}

# 4. CD deploys the app, in its two namespaces only. A namespace-scoped Azure RBAC
#    assignment is just a scope suffix; the namespace doesn't need to exist yet.
resource "azurerm_role_assignment" "cd_deploy" {
  for_each             = toset(var.app_namespaces)
  scope                = "${azurerm_kubernetes_cluster.this.id}/namespaces/${each.key}"
  role_definition_name = "Azure Kubernetes Service RBAC Writer"
  principal_id         = local.identities.principal_ids["cd-deploy"]
  principal_type       = "ServicePrincipal"
}

# 5. platform.yml installs CRDs and webhooks (Kyverno, OTel): cluster scope.
resource "azurerm_role_assignment" "platform_cluster_admin" {
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = local.identities.principal_ids["platform"]
  principal_type       = "ServicePrincipal"
}

# 6. `az aks get-credentials` (listClusterUserCredential) is a management-plane action:
#    the Kubernetes roles above don't cover it. With Entra auth the user kubeconfig holds
#    no secret, only the server URL and CA. id-tf-plan needs it too: azurerm reads the
#    cluster's kubeconfig attributes while refreshing state.
resource "azurerm_role_assignment" "cluster_user" {
  for_each             = toset(["cd-deploy", "platform", "tf-plan"])
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service Cluster User Role"
  principal_id         = local.identities.principal_ids[each.key]
  principal_type       = "ServicePrincipal"
}

# --- Federated credentials for workload identities ---
# They trust THIS cluster's issuer URL, which changes with every cluster, so they
# are created and destroyed with it. The identities themselves live in shared.

locals {
  workload_federation = merge(
    { for ns in var.app_namespaces : "ledger-api-${ns}" => {
      identity = "ledger-api"
      subject  = "system:serviceaccount:${ns}:ledger-api"
    } },
    {
      "kyverno" = {
        identity = "kyverno"
        subject  = "system:serviceaccount:kyverno:kyverno-admission-controller"
      }
    },
  )
}

resource "azurerm_federated_identity_credential" "workload" {
  for_each                  = local.workload_federation
  name                      = "aks-${each.key}"
  user_assigned_identity_id = local.shared.workload_identities[each.value.identity].id
  issuer                    = azurerm_kubernetes_cluster.this.oidc_issuer_url
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = each.value.subject
}
