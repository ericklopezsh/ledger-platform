# Workflows (planned)

All Azure access goes through OIDC (`permissions: id-token: write` + `azure/login` with a client ID, no secret). Identities live in [`infra/identities/`](../../infra/identities/).

| Workflow | Trigger | Steps | Identity |
|---|---|---|---|
| `infra.yml` | PR touching `infra/` | `fmt -check` · `validate` · `tflint` · `trivy config` · `plan` → PR comment | `id-tf-plan` (read only) |
| `infra.yml` | merge to `main` | apply the **reviewed plan** (artifact) after approval in environment `prod` | `id-tf-apply` |
| `infra.yml` | `schedule` daily | `plan -detailed-exitcode` → alert on drift | `id-tf-plan` |
| `ci.yml` | PR / merge touching `apps/` | pytest · docker build · `trivy image` (fail on CRITICAL) · SBOM (syft) · push `:<sha>` · `cosign sign` keyless → digest | `id-ci-push` (AcrPush) |
| `cd.yml` | after `ci.yml` on `main` | `helm upgrade` by digest → `ledger-dev` · smoke `/health` · approval · same digest → `ledger-prod` | `id-cd-deploy` (AKS RBAC Writer, namespace) |

Rules: plan on PR, apply on merge, nobody applies from a laptop · build once, deploy many (same digest dev → prod) · `concurrency` per state so two applies never race.
