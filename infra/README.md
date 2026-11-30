# infra · Terraform by layers

One Terraform root per layer, **one state per layer**, because each has its own lifecycle and owner. Lower layers never read upper ones: the cluster reads the shared layer's outputs (`terraform_remote_state`), never the other way round.

| Layer | Folder | Contains | Lifecycle | State key |
|---|---|---|---|---|
| 0 · Bootstrap | [`bootstrap/`](bootstrap/) | State storage account (script, no state) | Once | — |
| 0 · Identities | [`identities/`](identities/) | GitHub OIDC identities, one per job | Once | `identities.tfstate` |
| 2 · Shared | [`shared/`](shared/) | ACR (later: Key Vault) | Whole project | `shared.tfstate` |
| 3 · Cluster | [`cluster/`](cluster/) | VNet + AKS + role assignments | **Destroyed every session** | `cluster.tfstate` |
| — | [`modules/vnet/`](modules/vnet/) | VNet + subnets + optional NSGs | Reused | — |

Layer 1 (hub-spoke network, firewall, private DNS) is designed but not built: the trial can't afford it. See [docs/architecture.md](../docs/architecture.md#what-the-lab-leaves-out).

## Run order

```bash
az login
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)

# 0 · backend (writes infra/backend.hcl, git-ignored)
LOCATION=eastus2 infra/bootstrap/bootstrap.sh

# 2 · shared
cd infra/shared
terraform init -backend-config=../backend.hcl
terraform apply

# 3 · cluster
cd ../cluster
export TF_VAR_tfstate_storage_account=$(awk -F'"' '/storage_account_name/{print $2}' ../backend.hcl)
terraform init -backend-config=../backend.hcl
terraform apply                                     # 5-10 min
$(terraform output -raw get_credentials_command)    # kubectl via Entra (kubelogin)
```

End of session: `terraform destroy` in `cluster/`. The ACR and its images stay.

## Address plan

| Range | CIDR | Lives where |
|---|---|---|
| `vnet-aks` | `10.110.0.0/16` | Azure VNet |
| `snet-nodes` | `10.110.1.0/24` | Nodes only: with CNI Overlay, pods take no VNet IPs |
| Pod CIDR (overlay) | `10.244.0.0/16` | Inside the cluster, NATed to the node IP on egress |
| Service CIDR | `10.0.0.0/16` | Nowhere: kube-proxy rules. Must not overlap any routed VNet |

## The three cluster identities

| Identity | Used by | Role | Without it |
|---|---|---|---|
| Cluster (control plane) | AKS, to manage Azure resources | `Network Contributor` on `snet-nodes` | Nodes / load balancers can't use the subnet |
| Kubelet | Every node, to pull images | `AcrPull` on the ACR | `ImagePullBackOff`, `401 Unauthorized` |
| Human (Entra) | `kubectl` via `kubelogin` | `AKS RBAC Cluster Admin` | `Forbidden`, even as subscription Owner |

No local accounts, no admin user on the ACR, no stored secrets.
