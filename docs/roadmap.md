# Roadmap

The target is **complete, not complex**: every piece of a real delivery path exists once, in its simplest working form. Anything more expensive or heavier stays in the design ([architecture.md §8](architecture.md#8-what-the-lab-leaves-out)).

## Scope

| In | Out (designed only) |
|---|---|
| Terraform by layers, keyless remote state | Hub-spoke network, Azure Firewall |
| GitHub OIDC, one identity per job | Private cluster + self-hosted runner |
| ACR, Key Vault, Workload Identity, CSI driver | Private endpoints, ACR Premium |
| AKS: CNI Overlay + Cilium, Entra RBAC, app routing | Multiple pools, zones, autoscaler |
| CI: test, Trivy, SBOM, cosign; CD: Helm by digest dev → prod | GitOps (Flux / Argo CD) |
| Kyverno policies, audit → enforce | Defender for Containers, Azure Policy |
| OTel → Grafana LGTM in the cluster | Managed Prometheus / Grafana, App Insights |
| | Multi-region, database |

## Build order

```mermaid
flowchart LR
  s0["0 · Docs + diagrams"] --> s1["1 · GitHub repo<br/>+ identities"]
  s1 --> s2["2 · CI"]
  s2 --> s3["3 · Cluster v2"]
  s3 --> s4["4 · Manifests"]
  s4 --> s5["5 · Helm + CD"]
  s5 --> s6["6 · Key Vault + WI"]
  s6 --> s7["7 · Kyverno"]
  s7 --> s8["8 · OTel"]
  s8 --> s9["9 · infra.yml"]
```

| # | Step | Files | Done when |
|---|---|---|---|
| 0 | Docs and diagrams | `docs/`, READMEs | Read and agreed ✅ |
| 1 | GitHub repo, environments, variables; OIDC identities | `infra/identities/` | `azure/login` works in a test workflow with no secret |
| 2 | CI | `.github/workflows/ci.yml` | Merge pushes `:sha`, signed; `cosign verify` passes locally |
| 3 | Cluster v2: F4als_v7, Cilium, OIDC issuer, Workload Identity, CSI, app routing, admin group, CD/platform roles | `infra/cluster/` | `kubectl` works through the group; add-ons running |
| 4 | Plain manifests | `deploy/k8s/` | `curl https://<ingress>/api/health` answers; web → api only |
| 5 | Helm chart + CD | `deploy/helm/ledger/`, `cd.yml` | Merge reaches `ledger-dev`, approval promotes the same digest to prod |
| 6 | Key Vault + Workload Identity | `infra/shared/`, chart | Pod reads the secret from a mounted file; no secret in the cluster spec |
| 7 | Kyverno | `platform/kyverno/`, `platform.yml` | Unsigned image rejected in Enforce; signed one admitted |
| 8 | OpenTelemetry | `platform/otel/`, api instrumentation | A request shows as a trace in Grafana with its logs |
| 9 | Infra pipeline | `infra.yml` | PR shows the plan; merge applies after approval; session up/down from Actions |

Each step: done by hand once, broken on purpose once (see the [runbook](runbook.md)), then codified.

## Risks to watch

| Risk | Mitigation |
|---|---|
| One 8 GiB node can't hold app + Cilium + Kyverno + OTel + LGTM | Small requests, LGTM single pod; drop LGTM to traces only if needed |
| Kyverno reading signatures from ACR needs its own identity | `id-kyverno` with AcrPull via Workload Identity; verify the setup in the Kyverno docs of the installed version |
| Managed ingress offering changes over time | Check the current AKS app routing docs at step 4; plain manifests keep the switch cheap |
| Trial ends before step 9 | Steps are independent and documented; the design is presentable at any point |
