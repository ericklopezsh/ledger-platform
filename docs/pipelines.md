# Pipelines

Four workflows, one job each in mind. All Azure access is OIDC: `permissions: id-token: write` + `azure/login` with a client ID and **no secret**. Identities are described in [architecture.md §5](architecture.md#5-identities).

| Workflow | Owns | Triggers |
|---|---|---|
| `infra.yml` | Terraform layers `shared` and `cluster` | PR / merge on `infra/**`, daily schedule, manual start/stop |
| `ci.yml` | Build, scan, sign, push the images | PR / merge on `apps/**` |
| `cd.yml` | Helm release of the app in `ledger-dev` → `ledger-prod` | After `ci.yml` succeeds on `main`, manual redeploy |
| `platform.yml` | Kyverno, policies, OTel Collector, LGTM | Merge on `platform/**`, manual (after a new cluster) |

## infra.yml

```mermaid
flowchart LR
  pr["PR on infra/**"] --> chk["fmt -check · validate<br/>tflint · trivy config"]
  chk --> plan["plan -lock=false<br/>per changed layer"]
  plan --> cmt["plan as PR comment"]
  merge["merge to main"] --> plan2["plan -out tfplan<br/>upload artifact"]
  plan2 --> gate{{"environment prod<br/>manual approval"}}
  gate --> apply["apply tfplan<br/>(the reviewed one)"]
  cron["schedule daily"] --> drift["plan -detailed-exitcode<br/>shared only"]
  drift -- "exit 2" --> issue["open issue: drift"]
  manual["workflow_dispatch<br/>session = up / down"] --> sess["apply / destroy cluster layer"]
```

| Job | Identity | Notes |
|---|---|---|
| checks + plan on PR | `id-tf-plan` | `-lock=false`: a reader can't take the blob lease. Forks get this identity only |
| plan + apply on merge | `id-tf-plan` → `id-tf-apply` | Plan read-only, upload it, apply **that file** after approval. `cluster` is applied on merge only if a session is running: changing its code never creates a cluster |
| drift | `id-tf-plan` | Only `shared`: the cluster layer is destroyed between sessions, its drift is expected |
| session up/down | `id-tf-apply` | Replaces `terraform apply/destroy` from a laptop at the start/end of a session. `up` also triggers `platform.yml` |

Order inside one run: `shared` before `cluster` (the cluster reads its outputs). `concurrency: tfstate-<layer>` so two runs never race on one state.

## ci.yml

```mermaid
flowchart LR
  src["PR / merge on apps/**"] --> test["pytest"]
  test --> build["docker build<br/>api + web"]
  build --> trivy["trivy image<br/>fail on CRITICAL"]
  trivy --> sbom["SBOM (syft, SPDX)"]
  sbom --> main{"on main?"}
  main -- "no (PR)" --> done(["stop: nothing pushed"])
  main -- "yes" --> push["push :sha to ACR"]
  push --> sign["cosign sign --yes<br/>keyless (GitHub OIDC)"]
  sign --> att["attach SBOM as attestation"]
  att --> out(["output: digest"])
```

| Rule | Why |
|---|---|
| Tag = commit SHA, never `latest` | Traceable, and Kyverno rejects `latest` |
| PRs build and scan but never push | A PR from a fork must not write to the registry |
| Sign the **digest**, not the tag | A tag can move; the signature must not |
| Signing identity = `ci.yml` on `refs/heads/main` | Kyverno verifies exactly this subject |

Identity: `id-ci-push` (AcrPush on the ACR, nothing else).

## cd.yml

```mermaid
flowchart LR
  ci(["ci.yml succeeded on main<br/>digest"]) --> dev["helm upgrade --install<br/>ns ledger-dev, image@digest"]
  dev --> smoke["rollout status<br/>smoke test /health"]
  smoke --> gate{{"environment prod<br/>manual approval"}}
  gate --> prod["helm upgrade --install<br/>ns ledger-prod, same digest"]
  prod --> smoke2["rollout status<br/>smoke test /health"]
  smoke2 -- "fails" --> rb["helm rollback"]
```

- **Build once, deploy many:** the digest from CI goes to dev and then prod unchanged.
- `helm upgrade --atomic --wait`: a failed rollout rolls itself back.
- Identity `id-cd-deploy`: AKS RBAC Writer on the two namespaces only. It cannot touch `kyverno`, `kube-system` or other namespaces.
- Push-based on purpose ([ADR 0005](adr/0005-push-based-cd.md)).

## platform.yml

```mermaid
flowchart LR
  t["merge on platform/** · manual · session up"] --> k["helm upgrade kyverno"]
  k --> pol["apply policies<br/>(Audit or Enforce)"]
  t --> o["helm upgrade otel-collector"]
  t --> l["helm upgrade grafana LGTM"]
```

Identity `id-platform` (AKS RBAC Cluster Admin): add-ons install CRDs and webhooks, which need cluster scope. Runs behind environment `prod`. Helm, not Terraform: the add-ons follow the cluster's lifecycle, not Azure's.

## OIDC subjects

The federated credential's **subject** must match the claim GitHub sends exactly, or Entra answers `AADSTS700213`. GitHub includes immutable numeric IDs, `repo:<owner>@<owner_id>/<repo>@<repo_id>:…`, so a renamed or re-created repository inherits no trust. The table abbreviates that prefix as `repo:<owner>/ledger-platform`; the IDs come from `gh api repos/<owner>/ledger-platform --jq '.owner.id, .id'`.

| Identity | Subject |
|---|---|
| `id-tf-plan` | `repo:<owner>/ledger-platform:pull_request` and `repo:<owner>/ledger-platform:ref:refs/heads/main` (drift job) |
| `id-tf-apply` | `repo:<owner>/ledger-platform:environment:prod` |
| `id-ci-push` | `repo:<owner>/ledger-platform:ref:refs/heads/main` |
| `id-cd-deploy` | `repo:<owner>/ledger-platform:environment:prod` and `…:environment:dev` |
| `id-platform` | `repo:<owner>/ledger-platform:environment:prod` |

A job that declares `environment:` sends the environment subject, not the branch one. That is the most common mismatch.

## GitHub settings

**Environments:** `dev` (no gate), `prod` (required reviewer: the repo owner; deployment branch: `main` only).

**Repository variables** (not secrets: IDs are not credentials):

| Variable | Value from |
|---|---|
| `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` | `az account show` |
| `AZURE_CLIENT_ID_TF_PLAN`, `…_TF_APPLY`, `…_CI_PUSH`, `…_CD_DEPLOY`, `…_PLATFORM` | `terraform output` in `infra/identities` |
| `TFSTATE_STORAGE_ACCOUNT` | `infra/backend.hcl` |
| `ADMIN_GROUP_OBJECT_ID` | `az ad group show -g ledger-aks-admins --query id -o tsv` |
| `ACR_NAME`, `KEY_VAULT_NAME`, `LEDGER_API_CLIENT_ID`, `KYVERNO_CLIENT_ID` | `terraform output github_variables` in `shared` |
| `AKS_NAME`, `AKS_RESOURCE_GROUP` | `aks-ledger`, `rg-ledger-aks` (fixed names) |
| `KYVERNO_ACTION` (optional) | `Audit` (default) or `Deny` |

**Branch protection on `main`:** PR required, status checks `checks` (infra), `test`, `test-build-scan (api)`, `test-build-scan (web)` (ci) must pass, no force push.
