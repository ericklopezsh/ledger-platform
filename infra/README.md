# infra · Terraform by layers

One Terraform root per layer, **one state per layer**, because each has its own lifecycle and owner ([ADR 0001](../docs/adr/0001-terraform-state-per-layer.md)). Lower layers never read upper ones. Diagrams: [architecture.md §2](../docs/architecture.md#2-layers-and-state).

| Layer | Folder | Contains | Applied by | Lifecycle | Status |
|---|---|---|---|---|:-:|
| 0 · Bootstrap | [`bootstrap/`](bootstrap/) | State storage account (script) | Human | Once | ✅ |
| 0 · Identities | [`identities/`](identities/) | GitHub OIDC identities | Human | Once | 🟨 written |
| 2 · Shared | [`shared/`](shared/) | ACR · Key Vault · workload identities | `infra.yml` | Whole project | 🟨 KV written |
| 3 · Cluster | [`cluster/`](cluster/) | VNet · AKS · cluster-scoped roles | `infra.yml` | **Every session** | 🟨 v2 written |
| — | [`modules/vnet/`](modules/vnet/) | VNet + subnets + optional NSGs | — | — | ✅ |

Layer 1 (hub-spoke network, firewall, private DNS) is designed but not built: see [architecture.md §8](../docs/architecture.md#8-what-the-lab-leaves-out).

## Run order (by hand, before `infra.yml` exists)

```bash
az login
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
export TF_VAR_github_owner=<owner>
export TF_VAR_admin_group_object_id=$(az ad group show -g ledger-aks-admins --query id -o tsv)
export TF_VAR_tfstate_storage_account=$(awk -F'"' '/storage_account_name/{print $2}' infra/backend.hcl)

LOCATION=eastus2 infra/bootstrap/bootstrap.sh       # 0 · writes infra/backend.hcl (git-ignored)

for layer in identities shared cluster; do          # 0 → 2 → 3
  terraform -chdir=infra/$layer init -backend-config=../backend.hcl
  terraform -chdir=infra/$layer apply
done

$(terraform -chdir=infra/cluster output -raw get_credentials_command)
```

End of session: `terraform -chdir=infra/cluster destroy`. Identities, ACR, Key Vault and images stay.

## Address plan

| Range | CIDR | Lives where |
|---|---|---|
| `vnet-aks` | `10.110.0.0/16` | Azure VNet |
| `snet-nodes` | `10.110.1.0/24` | Nodes only: with CNI Overlay, pods take no VNet IPs |
| Pod CIDR (overlay) | `10.244.0.0/16` | Inside the cluster, NATed to the node IP on egress |
| Service CIDR | `10.0.0.0/16` | Nowhere: dataplane rules. Must not overlap any routed VNet |

## Naming and tags

`<type>-ledger[-<role>]`: `rg-ledger-shared`, `aks-ledger`, `id-ci-push`, `kv-ledger-<random>`. Globally unique names (ACR, Key Vault, storage) get a suffix. Every resource is tagged `project=ledger`, `layer=<layer>`, `managed-by=terraform`.

## Conventions

- Provider `azurerm ~> 5.13`, `.terraform.lock.hcl` committed.
- No `*.tfvars` in git: inputs come from env (`TF_VAR_*`) locally and from repository variables in CI.
- No secret values in Terraform: anything that would land in state is created by hand in Key Vault.
