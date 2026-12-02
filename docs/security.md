# Security

**Principle:** every stage from commit to running pod has one control, and no stage holds a long-lived credential.

```mermaid
flowchart LR
  code["1 · Code<br/>tflint · trivy config<br/>plan reviewed in PR"] --> build["2 · Build<br/>trivy image<br/>SBOM"]
  build --> sign["3 · Sign<br/>cosign keyless<br/>deploy by digest"]
  sign --> admit["4 · Admission<br/>Kyverno policies<br/>verifyImages"]
  admit --> run["5 · Runtime<br/>Workload Identity · Key Vault<br/>NetworkPolicy · non-root"]
  run --> obs["6 · Observe<br/>traces · metrics · logs"]
```

## Controls by stage

| Stage | Control | Fails when |
|---|---|---|
| Code | `terraform fmt/validate`, `tflint`, `trivy config` on `infra/` and `deploy/` | Misconfiguration (public blob, no TLS, privileged pod…) |
| Code | Plan posted on the PR, apply only of the reviewed plan | — (human review) |
| Build | `trivy image` | Any CRITICAL vulnerability with a fix available |
| Build | SBOM (syft, SPDX) attached as attestation | — (inventory for later CVEs) |
| Sign | cosign keyless: identity = `ci.yml` on `main`, logged in Rekor | — |
| Deploy | Helm by digest, same digest dev → prod | Digest missing |
| Admission | Kyverno (see below) | Unsigned image, foreign registry, root, no limits, `latest` |
| Runtime | Workload Identity + Key Vault CSI, NetworkPolicy, `runAsNonRoot`, read-only root FS where possible | — |
| Access | Entra ID + Azure RBAC on the cluster, local accounts disabled | — |

## Admission policies (Kyverno)

| Policy | Rule | Mode |
|---|---|---|
| `verify-images` | Images from our ACR must carry a cosign signature from issuer `https://token.actions.githubusercontent.com`, subject `https://github.com/<owner>/ledger-platform/.github/workflows/ci.yml@refs/heads/main` | Audit → Deny |
| `restrict-registries` | Only `<acr>.azurecr.io/*` | Audit → Deny |
| `disallow-latest-tag` | Digest references only (`@sha256:`), so no `:latest` | Deny |
| `require-non-root` | `runAsNonRoot: true`, no privilege escalation | Deny |
| `require-requests-limits` | CPU/memory requests and memory limit on every container | Deny |

Written as Kyverno `ValidatingPolicy` / `ImageValidatingPolicy` (CEL, `policies.kyverno.io/v1`). They select namespaces labelled `ledger.platform/managed=true`, so system namespaces never match and an add-on upgrade can't lock the cluster.

## Where are the secrets?

| Secret-like thing | Where it lives | Who can read it |
|---|---|---|
| Azure credentials for CI/CD | Nowhere. OIDC token from GitHub, exchanged per job, lives minutes | The job |
| Terraform state | Blob, Entra-only (account keys disabled), versioned | `id-tf-plan` (read), `id-tf-apply` |
| App secret (e.g. `LEDGER_SIGNING_KEY`) | Key Vault, created **by hand** with `az keyvault secret set`, never in Terraform (it would land in state) | `id-ledger-api` via Workload Identity |
| Cluster access | Entra token through `kubelogin`; no client certificate | Members of `ledger-aks-admins`, `id-cd-deploy` (namespaced), `id-platform` |
| Registry access | Entra tokens: kubelet `AcrPull`, CI `AcrPush`. ACR admin user disabled | Those identities |

Nothing in git: `.gitignore` blocks `.env`, keys, kubeconfigs, `*.tfstate`, `*.tfvars`, `backend.hcl`.

## Least privilege, checked

| Question | Answer |
|---|---|
| Can a PR from a fork write anything to Azure? | No. It gets `id-tf-plan` (Reader) and CI doesn't push on PRs |
| Can CD change Kyverno or delete the cluster? | No. AKS RBAC Writer on two namespaces only, no Azure role |
| Can `id-tf-apply` grant itself Owner? | No. RBAC Administrator is conditioned to a fixed list of roles |
| If a pod is compromised, what can it reach? | Its own Key Vault secret (read), and only the api if it is the web pod |
| If a GitHub token leaks? | Valid for minutes, bound to one repo/branch/environment |
