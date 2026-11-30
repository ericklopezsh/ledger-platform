# Layer 3 · Cluster

**Lifecycle:** created at the start of a session, destroyed at the end (`infra.yml` session up/down).

## Today (v1)

VNet `10.110.0.0/16` + `snet-nodes`, AKS Free tier, 1 × F2als_v7, Azure CNI Overlay, Entra ID + Azure RBAC, no local accounts. Roles: kubelet → AcrPull, cluster identity → Network Contributor on the subnet, the caller → AKS RBAC Cluster Admin.

## Target (v2)

| Change | Terraform | Why |
|---|---|---|
| Node `Standard_F4als_v7` | `default_node_pool.vm_size` | 8 GiB for the add-ons ([ADR 0006](../../docs/adr/0006-single-node-sizing.md)) |
| Cilium dataplane | `network_data_plane = "cilium"`, `network_policy = "cilium"` | NetworkPolicy enforcement |
| OIDC issuer + Workload Identity | `oidc_issuer_enabled`, `workload_identity_enabled` | Pods get Entra tokens without secrets |
| Key Vault CSI driver | `key_vault_secrets_provider { secret_rotation_enabled = true }` | Mount Key Vault secrets as files |
| Managed ingress | `web_app_routing { … }` | `/` → web, `/api` → api |
| Human access by group | `admin_group_object_id` variable instead of the caller | In CI the caller is `id-tf-apply`, not a person |
| `id-cd-deploy` → AKS RBAC Writer | Scope `<cluster id>/namespaces/ledger-dev` and `…/ledger-prod` | Namespaced deploys only |
| `id-platform` → AKS RBAC Cluster Admin | Cluster | Installs CRDs and webhooks |
| Federated credentials | `id-ledger-api` → `system:serviceaccount:ledger-dev:ledger-api` and `ledger-prod`; `id-kyverno` → `system:serviceaccount:kyverno:kyverno-admission-controller` | Bound to this cluster's `oidc_issuer_url` |

Reads: `shared` (ACR, Key Vault, workload identities) and `identities` (principal IDs) through `terraform_remote_state`.

## Outputs
`cluster_name`, `resource_group`, `node_resource_group`, `oidc_issuer_url`, `kubelet_object_id`, `cluster_identity_principal_id`, `get_credentials_command`.
