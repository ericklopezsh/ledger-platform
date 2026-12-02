# Architecture

How a platform team would run this on Azure, and the slice actually built on a 4 vCPU trial subscription. Knowing **what was cut and why** matters as much as the full design.

| Doc | Covers |
|---|---|
| This page | Context, layers, network, cluster, identities, commit → pod |
| [pipelines.md](pipelines.md) | The four workflows, OIDC subjects, environments, variables |
| [security.md](security.md) | DevSecOps controls, least privilege, where the secrets are (nowhere) |
| [runbook.md](runbook.md) | How to diagnose the failures this design can produce |
| [roadmap.md](roadmap.md) | Build order and definition of done per step |
| [adr/](adr/) | Decisions and their trade-offs |
| [platform-architecture.excalidraw](platform-architecture.excalidraw) | One-page diagram (open at excalidraw.com) |

## 1. Context

```mermaid
flowchart LR
  dev([Developer]) -- "PR / merge" --> gh["GitHub<br/>repo + Actions"]
  gh -- "OIDC token" --> entra["Entra ID<br/>federated credentials"]
  entra -- "access token<br/>(minutes)" --> gh
  gh -- "terraform" --> az["Azure<br/>RGs · ACR · Key Vault · VNet · AKS"]
  gh -- "push image + signature" --> acr[(ACR)]
  gh -- "helm upgrade by digest" --> aks["AKS"]
  acr -- "pull (kubelet AcrPull)" --> aks
  user([User]) -- "HTTP" --> aks
  admin([Platform engineer]) -- "kubectl via Entra<br/>(kubelogin)" --> aks
```

## 2. Layers and state

Each layer is its own Terraform root and state, because each has its own lifecycle and owner. **Lower layers never read upper ones.** See [ADR 0001](adr/0001-terraform-state-per-layer.md).

```mermaid
flowchart BT
  boot["0 · bootstrap<br/>state storage (script)"]
  ids["0 · identities<br/>GitHub OIDC identities"]
  shared["2 · shared<br/>ACR · Key Vault · workload identities"]
  cluster["3 · cluster<br/>VNet · AKS · cluster-scoped roles · federated creds"]
  platform["4 · platform<br/>Kyverno · OTel · LGTM (Helm)"]
  apps["5 · apps<br/>ledger chart (Helm)"]
  ids --> boot
  shared --> boot
  cluster -- "remote_state" --> shared
  cluster -- "remote_state" --> ids
  platform --> cluster
  apps --> platform
```

| Layer | Folder | Applied by | Lifecycle | State key |
|---|---|---|---|---|
| 0 · Bootstrap | `infra/bootstrap` | Human, script | Once | — |
| 0 · Identities | `infra/identities` | Human (the pipeline can't create its own identity) | Once | `identities.tfstate` |
| 1 · Network hub | — | Designed only | — | — |
| 2 · Shared | `infra/shared` | `infra.yml` | Whole project | `shared.tfstate` |
| 3 · Cluster | `infra/cluster` | `infra.yml` (also start/stop session) | **Destroyed every session** | `cluster.tfstate` |
| 4 · Platform | `platform/` | `platform.yml` (Helm) | Reinstalled with the cluster | Helm releases |
| 5 · Apps | `deploy/helm/ledger` | `cd.yml` (Helm) | Every merge | Helm releases |

**Why some roles live in the cluster layer:** anything scoped to the cluster (namespace roles for CD, federated credentials bound to the cluster's OIDC issuer URL) dies with it, so it is recreated with it. Identities themselves live in lower layers and survive.

## 3. Network

```mermaid
flowchart TB
  internet((Internet))
  subgraph vnet["vnet-aks 10.110.0.0/16"]
    subgraph snet["snet-nodes 10.110.1.0/24"]
      n1["node 10.110.1.4<br/>F4als_v7 · Azure Linux"]
    end
  end
  subgraph overlay["pod CIDR 10.244.0.0/16 (overlay, not in the VNet)"]
    pods["pods"]
  end
  svc["service CIDR 10.0.0.0/16<br/>kube-proxy / Cilium rules only"]
  lb["Standard LB + public IP<br/>(node RG, owned by AKS)"]
  internet -- "ingress (app routing)" --> lb --> n1
  n1 -- "egress, SNAT" --> lb
  n1 --- pods
  pods --- svc
```

| Range | CIDR | Lives where |
|---|---|---|
| `vnet-aks` | `10.110.0.0/16` | Azure VNet |
| `snet-nodes` | `10.110.1.0/24` | Nodes only. With CNI Overlay, pods take no VNet IPs ([ADR 0003](adr/0003-azure-cni-overlay.md)) |
| Pod CIDR | `10.244.0.0/16` | Inside the cluster; NATed to the node IP on egress |
| Service CIDR | `10.0.0.0/16` | Nowhere: dataplane rules. Must not overlap any routed VNet |
| `kube-dns` | `10.0.0.10` | Inside the service CIDR |

Dataplane: **Azure CNI Overlay + Cilium** (network policies enforced by Cilium/eBPF).

## 4. The cluster from inside

```mermaid
flowchart LR
  ing["app-routing-system<br/>managed ingress"]
  subgraph prod["ns ledger-prod (same in ledger-dev)"]
    web["web<br/>nginx unprivileged"]
    api["api · FastAPI<br/>OTel SDK"]
    sa["ServiceAccount ledger-api<br/>Workload Identity"]
    csi["Secrets Store CSI<br/>SecretProviderClass"]
  end
  subgraph kyv["ns kyverno"]
    kyverno["admission controller<br/>(webhook)"]
  end
  subgraph obs["ns observability"]
    col["OTel Collector"]
    lgtm["Grafana LGTM<br/>Tempo · Loki · Prometheus · Grafana"]
  end
  kv[("Key Vault")]
  ing -- "/" --> web
  ing -- "/api" --> api
  web -- "NetworkPolicy: only web → api:8000" --> api
  api --- sa
  sa -. "federated token" .-> kv
  csi -- "mount secret" --> api
  api -- "OTLP" --> col --> lgtm
  kyverno -. "validates every Pod" .-> prod
```

| Namespace | Contents | Installed by |
|---|---|---|
| `ledger-dev`, `ledger-prod` | The app, one release each ([ADR 0004](adr/0004-environments-as-namespaces.md)) | `cd.yml` |
| `kyverno` | Admission controller + policies | `platform.yml` |
| `observability` | OTel Collector + Grafana LGTM ([ADR 0007](adr/0007-in-cluster-observability.md)) | `platform.yml` |
| `app-routing-system` | Managed ingress controller | AKS add-on (Terraform) |
| `kube-system` | CoreDNS, Cilium, CSI driver, metrics-server | AKS |

Sizing: one `Standard_F4als_v7` node (4 vCPU, 8 GiB) uses the whole trial quota ([ADR 0006](adr/0006-single-node-sizing.md)).

## 5. Identities

No identity has a secret. GitHub uses federated credentials (OIDC), Azure resources use managed identities, pods use Workload Identity, humans use Entra ID.

```mermaid
flowchart LR
  subgraph gh["GitHub Actions (OIDC)"]
    p[id-tf-plan]
    a[id-tf-apply]
    c[id-ci-push]
    d[id-cd-deploy]
    pl[id-platform]
  end
  subgraph wl["Workloads (Workload Identity)"]
    api[id-ledger-api]
    ky[id-kyverno]
  end
  subgraph az["Azure (managed)"]
    cp[cluster identity]
    kl[kubelet identity]
  end
  hum["Entra group<br/>ledger-aks-admins"]
  p -- "Reader · Blob Data Reader" --> sub[("subscription / state")]
  a -- "Contributor · RBAC Admin (conditioned) · Blob Data Contributor" --> sub
  c -- "AcrPush" --> acr[(ACR)]
  kl -- "AcrPull" --> acr
  ky -- "AcrPull (read signatures)" --> acr
  api -- "Key Vault Secrets User" --> kv[(Key Vault)]
  cp -- "Network Contributor" --> snet[snet-nodes]
  d -- "AKS RBAC Writer" --> ns["ns ledger-dev / ledger-prod"]
  pl -- "AKS RBAC Cluster Admin" --> aks[AKS API]
  hum -- "AKS RBAC Cluster Admin" --> aks
```

| Identity | Defined in | Role | Scope | Role assigned in |
|---|---|---|---|---|
| `id-tf-plan` | identities | Reader + Storage Blob Data Reader | Subscription + state account | identities |
| `id-tf-apply` | identities | Contributor + RBAC Administrator (only the roles below) + Storage Blob Data Contributor | Subscription + state account | identities |
| `id-ci-push` | identities | AcrPush | ACR | shared |
| `id-cd-deploy` | identities | AKS RBAC Writer | `ledger-dev`, `ledger-prod` namespaces | cluster |
| `id-platform` | identities | AKS RBAC Cluster Admin | Cluster | cluster |
| `id-cd-deploy`, `id-platform`, `id-tf-plan` | identities | AKS Cluster User Role (`get-credentials` only) | Cluster | cluster |
| `id-ledger-api` | shared | Key Vault Secrets User | Key Vault | shared (federated cred in cluster) |
| `id-kyverno` | shared | AcrPull | ACR | shared (federated cred in cluster) |
| Cluster | AKS | Network Contributor | `snet-nodes` | cluster |
| Kubelet | AKS | AcrPull | ACR | cluster |
| Humans | Entra group | AKS RBAC Cluster Admin | Cluster | cluster |

## 6. From a commit to a pod

```mermaid
sequenceDiagram
  autonumber
  actor Dev as Developer
  participant GH as GitHub Actions
  participant Entra as Entra ID
  participant ACR
  participant AKS as AKS API
  participant Kyv as Kyverno
  participant Node as Node (kubelet)
  participant KV as Key Vault
  Dev->>GH: merge to main (apps/ changed)
  GH->>GH: pytest, build, trivy image, SBOM
  GH->>Entra: OIDC token (sub = repo ref main)
  Entra-->>GH: access token for id-ci-push
  GH->>ACR: push ledger-api:sha + cosign signature
  GH->>Entra: OIDC token (sub = environment)
  Entra-->>GH: access token for id-cd-deploy
  GH->>AKS: helm upgrade ledger, image@sha256 (ledger-dev)
  AKS->>Kyv: admission review
  Kyv->>ACR: fetch signature (id-kyverno)
  Kyv-->>AKS: allowed (signed by ci.yml on main)
  AKS->>Node: schedule pod
  Node->>ACR: pull by digest (kubelet AcrPull)
  Node->>KV: CSI mount via Workload Identity (id-ledger-api)
  GH->>AKS: smoke test /health, then approval, same digest to ledger-prod
```

## 7. Production vs this lab

| Aspect | Production | Lab (trial) | Why |
|---|---|---|---|
| Tier | Standard (99.95 % SLA with zones) | Free | Cost |
| Node pools | System (3 nodes, zones, `CriticalAddonsOnly`) + autoscaled user pools | 1 × F4als_v7 does everything | 4 vCPU quota |
| API access | Private cluster + self-hosted runner, or authorized IP ranges | Public + Entra RBAC | No private runner |
| Network | Hub-spoke, CNI Overlay + Cilium | Single VNet, CNI Overlay + Cilium | Hub costs |
| Egress | UDR → Azure Firewall / NAT Gateway | Load balancer | Firewall ≈ 1.25 USD/h |
| Ingress | App Gateway WAF / Front Door | App routing add-on | Cost |
| ACR / Key Vault | Premium + private endpoints, public access off | Basic / Standard, public | Premium ≈ 1.7 USD/day |
| Environments | Separate clusters (or subscriptions) | Namespaces on one cluster | Quota |
| Upgrades | Auto-upgrade channel, maintenance windows, surge | Recreated every session | No quota left for surge |
| Security | Defender for Containers, Azure Policy, Kyverno | Kyverno | Cost |
| Observability | Managed Prometheus, Managed Grafana, App Insights | OTel → Grafana LGTM in cluster | Ingestion cost |
| Local accounts | Disabled | Disabled | Same |

## 8. What the lab leaves out

- **Private cluster + self-hosted runner:** an API server without a public IP needs a runner inside the VNet (or Actions Runner Controller). Typical for banking; explained, not built.
- **Private endpoints for ACR and Key Vault:** private DNS zone + endpoint in a `snet-private-endpoints`, public access disabled. ACR needs Premium.
- **Hub-spoke with Azure Firewall:** egress through the hub with a UDR `0.0.0.0/0 → firewall`.
- **GitOps (Flux / Argo CD):** the alternative to push-based CD ([ADR 0005](adr/0005-push-based-cd.md)).
- **Multi-region / DR:** ACR geo-replication, one cluster per region, Front Door in front.
- **A database:** the API is in memory on purpose. Next step would be PostgreSQL Flexible Server with Entra auth through the same Workload Identity.

## 9. Cost per session (eastus2)

| Running | ≈ USD/h |
|---|---|
| Cluster (1 × F4als_v7 + disk + LB + 2 IPs) | ~0.30 |
| ACR Basic (24/7) | 0.007 |
| Key Vault | cents per month |
| GitHub Actions (private repo) | 2 000 free min/month |

The cluster is destroyed at the end of every session. The expensive part is forgetting, not using.
