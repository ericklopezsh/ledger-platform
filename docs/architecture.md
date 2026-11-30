# Architecture

How a platform team would run this on Azure, and which slice is actually built on a 4 vCPU trial subscription. Knowing **what was cut and why** matters as much as the full design.

Diagram: [`platform-architecture.excalidraw`](platform-architecture.excalidraw) (open at excalidraw.com).

## The full picture

```
                         GitHub (repo)
   ┌──────────────────────────────────────────────────────────────────┐
   │ PR ──► infra.yml: fmt · validate · tflint · trivy config · plan   │
   │ merge ─► infra.yml: apply  (environment "prod" = approval)        │
   │ PR ──► ci.yml: test · build · trivy image · SBOM                  │
   │ merge ─► ci.yml: push ACR (tag = SHA) · cosign sign · digest      │
   │        └► cd.yml: helm upgrade dev ─► approval ─► helm upgrade    │
   └───────────────┬──────────────────────────────────────────────────┘
                   │ OIDC (GitHub token → Entra token, no secrets)
                   ▼
   Entra ID: one identity per job (plan / apply / push / deploy)
                   │
   ┌───────────────▼──────────────────────────────────────────────────┐
   │ Azure                                                             │
   │  hub VNet: firewall · bastion · private DNS                       │
   │     │ peering + UDR (egress through the hub)                      │
   │  spoke VNet aks: snet-nodes · snet-ingress · snet-private-endpoints│
   │     ├─ AKS (private or authorized IPs, Entra + Azure RBAC)        │
   │     │    system pool (zones 1-3) · user pool (autoscaler)         │
   │     │    add-ons: ingress · Workload Identity · Key Vault CSI ·   │
   │     │             Kyverno · OpenTelemetry/Prometheus              │
   │     ├─ ACR Premium ── private endpoint                            │
   │     └─ Key Vault   ── private endpoint                            │
   │  Log Analytics / Managed Prometheus / Grafana                     │
   └───────────────────────────────────────────────────────────────────┘
```

## Layers

Each layer is its own Terraform state (or pipeline) because it has its own lifecycle and owner. **Lower layers never depend on upper ones.**

| Layer | Contains | Changed by | How often | Here |
|---|---|---|---|---|
| 0 · Bootstrap | State storage, GitHub OIDC identities | Platform, script | Once | `infra/bootstrap`, `infra/identities` |
| 1 · Network | Hub-spoke, peerings, UDR, private DNS, firewall | Network / platform | Rarely | Designed only |
| 2 · Shared services | ACR, Key Vault, Log Analytics | Platform | Rarely | `infra/shared` |
| 3 · Cluster | AKS, node pools, role assignments, Azure add-ons | Platform | Monthly (upgrades) | `infra/cluster` |
| 4 · Cluster add-ons | Ingress, Kyverno, monitoring | Platform (Helm / GitOps) | Weekly | `platform/` |
| 5 · Apps | Team deployments (Helm) | Product teams via CD | Many times a day | `deploy/` |

## From a commit to a pod

1. A PR triggers the pipeline: infra, app or both.
2. The runner asks GitHub for an OIDC token.
3. Entra exchanges it for an access token for the identity matching that job.
4. CI pushes the image and its cosign signature to the ACR (`AcrPush`).
5. CD runs `helm upgrade` **by digest**.
6. Kyverno verifies the signature at admission.
7. The kubelet pulls the image (`AcrPull`, kubelet identity).
8. The pod reads its secrets from Key Vault through Workload Identity.
9. The OpenTelemetry Collector exports traces, metrics and logs.

## Identities: no secret anywhere

| Identity | Used by | Role | Scope |
|---|---|---|---|
| `id-tf-plan` | GitHub, on PR | Reader + Storage Blob Data Reader | Subscription / state |
| `id-tf-apply` | GitHub, on merge | Contributor + UAA (conditioned) | Subscription or RGs |
| `id-ci-push` | GitHub CI | AcrPush | ACR |
| `id-cd-deploy` | GitHub CD | AKS RBAC Writer | Namespace |
| Cluster (control plane) | AKS | Network Contributor | Node subnet |
| Kubelet | Nodes | AcrPull | ACR |
| App workload identity | Pod `ledger-api` | Key Vault Secrets User | Key Vault |
| Humans | `kubectl` | AKS RBAC Reader / Admin via Entra groups | Cluster / namespace |

GitHub uses federated credentials (OIDC), Azure uses managed identities, pods use Workload Identity.

## DevSecOps controls along the path

| Stage | Control |
|---|---|
| Code | `tflint`, `trivy config`, plan reviewed in the PR |
| Build | `trivy image` (CRITICAL fails), SBOM with syft |
| Sign | cosign keyless (OIDC), deploy by digest |
| Admission | Kyverno `verifyImages` + policies, audit → enforce |
| Runtime | Workload Identity, Key Vault, least privilege per namespace, NetworkPolicy |
| Observe | OTel traces, metrics and logs; SLOs and alerts |

## Production vs this lab

| Aspect | Production | Lab (trial) | Why |
|---|---|---|---|
| Tier | Standard (99.95 % SLA with zones) | Free | Cost |
| Node pools | System (3 nodes, zones, `CriticalAddonsOnly`) + autoscaled user pools | 1 system node does everything | 4 vCPU quota |
| API access | Private cluster or authorized IP ranges | Public + Entra RBAC | A GitHub runner would need private networking |
| Network | CNI Overlay (+ Cilium), network policies | CNI Overlay | Same |
| Egress | UDR → Azure Firewall / NAT Gateway | Load balancer | Cost |
| ACR / Key Vault | Premium + private endpoints, no public access | Basic, public | Premium ≈ 1.7 USD/day |
| Upgrades | Auto-upgrade channel, maintenance windows, surge | Manual | — |
| Security | Defender for Containers, Azure Policy / Kyverno, signed images | Kyverno | Cost |
| Observability | Container Insights, Managed Prometheus, Grafana, OTel | OTel | Cost |
| Local accounts | Disabled | Disabled | Same |

## What the lab leaves out

- **Private cluster + self-hosted runner:** an API server without a public IP needs a runner inside the VNet. Typical for banking; explained, not built.
- **Private endpoints for ACR and Key Vault:** require ACR Premium. Pattern: private DNS zone + endpoint in `snet-private-endpoints`.
- **Azure Firewall** (~1.25 USD/h): replaced by an NVA in earlier practice to learn the UDR pattern.
- **Multi-region / DR:** ACR geo-replication, one cluster per region, Front Door in front.

## Cost per session (eastus2)

| Running | ≈ USD/h |
|---|---|
| Cluster (1 × F2als_v7 node + disk + LB + IP) | 0.18 |
| ACR Basic (24/7) | 0.007 |
| Key Vault | cents per month |

The cluster is destroyed at the end of every session. The expensive part is forgetting, not using.
