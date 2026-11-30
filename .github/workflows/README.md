# Workflows

**Status:** planned. Full design with diagrams: [docs/pipelines.md](../../docs/pipelines.md).

| File | Does | Identity |
|---|---|---|
| `ci.yml` | pytest · build · trivy image · SBOM · push `:sha` · cosign sign | `id-ci-push` |
| `cd.yml` | helm by digest → `ledger-dev` · smoke · approval → `ledger-prod` | `id-cd-deploy` |
| `platform.yml` | Kyverno + policies, OTel Collector, Grafana LGTM | `id-platform` |
| `infra.yml` | PR: checks + plan · merge: approved apply · daily drift · session up/down | `id-tf-plan`, `id-tf-apply` |

Every job: `permissions: { id-token: write, contents: read }` plus only what it needs (`pull-requests: write` to comment the plan). Actions pinned by commit SHA.
