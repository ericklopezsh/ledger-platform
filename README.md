# Ledger Platform · from a commit to a pod on AKS

A tiny payments ledger (FastAPI API + static web front) shipped to Azure Kubernetes Service the way a platform team would do it: infrastructure in Terraform by layers, delivery with GitHub Actions over OIDC, images scanned and signed, admission guarded by Kyverno, secrets from Key Vault through Workload Identity, and telemetry with OpenTelemetry. **Zero stored secrets.**

The app is deliberately small. The platform around it is the point. The goal is **complete, not complex**: every piece of a real delivery path, once, in its simplest working form.

```mermaid
flowchart LR
  dev([Developer]) -- "PR / merge" --> gha["GitHub Actions"]
  gha -- "OIDC" --> entra["Entra ID"]
  gha -- "terraform" --> azure["Azure<br/>ACR · Key Vault · VNet · AKS"]
  gha -- "push + cosign sign" --> acr[(ACR)]
  gha -- "helm by digest" --> aks["AKS"]
  acr -- "AcrPull" --> aks
  aks --> kyverno["Kyverno<br/>verify signature"]
  aks --> kv["Key Vault<br/>Workload Identity"]
  aks --> otel["OTel Collector<br/>→ Grafana LGTM"]
```

## Documentation

| Doc | Read it for |
|---|---|
| [Architecture](docs/architecture.md) | Context, layers, network, cluster, identities, commit → pod, production vs lab |
| [Pipelines](docs/pipelines.md) | `infra.yml`, `ci.yml`, `cd.yml`, `platform.yml`, OIDC subjects, GitHub settings |
| [Security](docs/security.md) | Controls per stage, Kyverno policies, where the secrets are |
| [Runbook](docs/runbook.md) | Diagnosing what this platform can break |
| [Roadmap](docs/roadmap.md) | Scope, build order, definition of done |
| [Bring-up](docs/bring-up.md) | First deployment from an empty subscription, step by step |
| [Diagram](docs/platform-architecture.excalidraw) | One-page view (open at excalidraw.com) |

## Status

| Piece | Folder | Status |
|---|---|:-:|
| API + web, non-root containers | [`apps/`](apps/) | ✅ |
| State backend, keyless storage | [`infra/bootstrap/`](infra/bootstrap/) | ✅ |
| ACR, admin user disabled | [`infra/shared/`](infra/shared/) | ✅ |
| AKS v1: CNI Overlay, Entra + Azure RBAC, no local accounts, kubelet `AcrPull` | [`infra/cluster/`](infra/cluster/) | ✅ |
| Docs, diagrams, ADRs | [`docs/`](docs/) | ✅ |
| GitHub OIDC identities, one per job | [`infra/identities/`](infra/identities/) | 🟨 |
| CI: test · build · Trivy · SBOM · cosign · push | [`.github/workflows/`](.github/workflows/) | 🟨 |
| AKS v2: Cilium, Workload Identity, CSI, app routing | [`infra/cluster/`](infra/cluster/) | 🟨 |
| Manifests: probes, limits, NetworkPolicy, Ingress | [`deploy/k8s/`](deploy/k8s/) | 🟨 |
| Helm chart + CD: digest dev → approval → prod | [`deploy/helm/ledger/`](deploy/helm/ledger/) | 🟨 |
| Key Vault + Workload Identity | [`infra/shared/`](infra/shared/) | 🟨 |
| Kyverno policies | [`platform/kyverno/`](platform/kyverno/) | 🟨 |
| OpenTelemetry → Grafana LGTM | [`platform/otel/`](platform/otel/) | 🟨 |
| Infra pipeline: plan on PR, apply on merge, drift, session up/down | [`.github/workflows/`](.github/workflows/) | 🟨 |

🟨 = code written and validated locally (`terraform validate`, `pytest`, `helm lint`), not applied yet. Bring-up order: [docs/bring-up.md](docs/bring-up.md).

## Repository layout

```
apps/                 api (FastAPI) and web (nginx unprivileged)
infra/
  bootstrap/          layer 0: state backend (script)
  identities/         layer 0: GitHub OIDC identities
  shared/             layer 2: ACR, Key Vault, workload identities
  cluster/            layer 3: VNet + AKS + cluster-scoped roles + federated creds
  modules/vnet/       reusable module
deploy/
  k8s/                plain manifests
  helm/ledger/        chart
platform/
  ledger/             app namespaces + Key Vault SecretProviderClass
  kyverno/            admission policies
  otel/               collector + Grafana LGTM
  versions.env        pinned chart / image versions
.github/workflows/    infra.yml · ci.yml · cd.yml · platform.yml (+ reusable deploy, terraform-plan/apply, oidc-smoke)
docs/                 architecture, pipelines, security, runbook, roadmap, ADRs, diagram
scripts/diag.sh       read-only diagnostics bundle for troubleshooting
```

## Design decisions

| ADR | Decision |
|---|---|
| [0001](docs/adr/0001-terraform-state-per-layer.md) | One Terraform state per layer |
| [0002](docs/adr/0002-oidc-over-stored-secrets.md) | OIDC federation instead of stored credentials |
| [0003](docs/adr/0003-azure-cni-overlay.md) | Azure CNI Overlay for pod networking |
| [0004](docs/adr/0004-environments-as-namespaces.md) | Environments as namespaces on one cluster |
| [0005](docs/adr/0005-push-based-cd.md) | Push-based CD with Helm instead of GitOps |
| [0006](docs/adr/0006-single-node-sizing.md) | One F4als_v7 node, recreated every session |
| [0007](docs/adr/0007-in-cluster-observability.md) | Observability inside the cluster |

## Quick start

See [infra/README.md](infra/README.md#run-order-by-hand-before-inframl-exists). Destroy the cluster at the end of every session.

## Conventions

[Conventional Commits](https://www.conventionalcommits.org) scoped by component (`api`, `web`, `tf`, `k8s`, `helm`, `ci`, `kyverno`, `otel`, `adr`, `repo`). No secrets, kubeconfigs, `*.tfstate`, `*.tfvars`, `backend.hcl` or `.env` files in git.
