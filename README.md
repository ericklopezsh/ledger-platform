# Ledger Platform · from a commit to a pod on AKS

A tiny payments ledger (FastAPI API + static web front) shipped to Azure Kubernetes Service the way a platform team would do it: infrastructure in Terraform by layers, delivery with GitHub Actions over OIDC, images scanned and signed, admission guarded by Kyverno, and telemetry with OpenTelemetry. **Zero stored secrets.**

The app is deliberately small. The platform around it is the point.

```mermaid
flowchart LR
  dev[PR / merge] --> gha[GitHub Actions]
  gha -- OIDC --> entra[Entra ID]
  gha -- terraform --> azure[Azure: ACR · Key Vault · VNet]
  gha -- push + cosign --> acr[ACR]
  gha -- helm by digest --> aks[AKS]
  acr -- AcrPull --> aks
  aks --> kyverno[Kyverno: verify signature]
  aks --> kv[Key Vault via Workload Identity]
  aks --> otel[OpenTelemetry Collector]
```

Full design, identities, controls and lab-vs-production trade-offs: [docs/architecture.md](docs/architecture.md).

## Status

| Piece | Folder | Status |
|---|---|:-:|
| API + web, non-root containers | [`apps/`](apps/) | ✅ |
| State backend, keyless storage | [`infra/bootstrap/`](infra/bootstrap/) | ✅ |
| ACR, admin user disabled | [`infra/shared/`](infra/shared/) | ✅ |
| AKS: CNI Overlay, Entra + Azure RBAC, no local accounts, kubelet `AcrPull` | [`infra/cluster/`](infra/cluster/) | ✅ |
| Manifests: probes, limits, NetworkPolicy, Ingress | [`deploy/k8s/`](deploy/k8s/) | ⬜ |
| Helm chart, values per environment | [`deploy/helm/ledger/`](deploy/helm/ledger/) | ⬜ |
| GitHub OIDC identities, one per job | [`infra/identities/`](infra/identities/) | ⬜ |
| CI: test · build · Trivy · SBOM · cosign · push | [`.github/workflows/`](.github/workflows/) | ⬜ |
| CD: helm by digest, dev → approval → prod | [`.github/workflows/`](.github/workflows/) | ⬜ |
| Infra pipeline: plan on PR, apply on merge, drift | [`.github/workflows/`](.github/workflows/) | ⬜ |
| Key Vault + Workload Identity + CSI driver | `infra/shared/` | ⬜ |
| Kyverno policies | [`platform/kyverno/`](platform/kyverno/) | ⬜ |
| OpenTelemetry | [`platform/otel/`](platform/otel/) | ⬜ |

## Repository layout

```
apps/                 api (FastAPI) and web (nginx unprivileged)
infra/
  bootstrap/          layer 0: state backend (script)
  identities/         layer 0: GitHub OIDC identities
  shared/             layer 2: ACR, Key Vault
  cluster/            layer 3: VNet + AKS + role assignments
  modules/vnet/       reusable module
deploy/
  k8s/                plain manifests
  helm/ledger/        chart
platform/
  kyverno/            admission policies
  otel/               collector and instrumentation
.github/workflows/    infra.yml · ci.yml · cd.yml
docs/                 architecture, ADRs, diagram
```

## Quick start

```bash
az login
LOCATION=eastus2 infra/bootstrap/bootstrap.sh        # once
```

Then each layer in order, as described in [infra/README.md](infra/README.md). Destroy the cluster at the end of every session.

## Design decisions

- [0001 · One Terraform state per layer](docs/adr/0001-terraform-state-per-layer.md)
- [0002 · OIDC federation instead of stored credentials](docs/adr/0002-oidc-over-stored-secrets.md)
- [0003 · Azure CNI Overlay for pod networking](docs/adr/0003-azure-cni-overlay.md)

## Conventions

[Conventional Commits](https://www.conventionalcommits.org) scoped by component (`api`, `web`, `tf`, `k8s`, `helm`, `ci`, `kyverno`, `otel`, `adr`, `repo`). No secrets, kubeconfigs, `*.tfstate`, `backend.hcl` or `.env` files in git.
