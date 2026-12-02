# Bring-up

First deployment of the whole platform on an empty subscription, in order. Each step ends with how to verify it worked.

Cost: the cluster costs ~0.30 USD/h; everything else costs cents per day. Steps 1–3 don't create the cluster; run `session down` at the end of every session.

## 0 · Prerequisites (once)

| Need | Check |
|---|---|
| `az`, `terraform` ≥ 1.9, `kubectl`, `kubelogin`, `helm`, `gh`, `docker`, `cosign`, `jq` | `<tool> version` |
| `az login` as subscription Owner | `az account show` |
| Entra group `ledger-aks-admins` containing the platform engineers | `az ad group create --display-name ledger-aks-admins --mail-nickname ledger-aks-admins` · `az ad group member add -g ledger-aks-admins --member-id <object-id>` |
| Public repository, or GitHub Pro/Team (environment reviewers aren't available on free private repositories) | Settings → Environments |
| `gh auth login` with `repo` scope | `gh auth status` |

**No repository secrets.** Azure access is OIDC; the repository holds only variables (IDs, not credentials).

**On a fresh fork,** disable Actions (Settings → Actions → General) until step 2 is done: the workflows need the variables those steps create.

```bash
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
export TF_VAR_github_owner=<owner>
read TF_VAR_github_owner_id TF_VAR_github_repo_id < <(gh api repos/$TF_VAR_github_owner/ledger-platform --jq '"\(.owner.id) \(.id)"') && export TF_VAR_github_owner_id TF_VAR_github_repo_id
export TF_VAR_admin_group_object_id=$(az ad group show -g ledger-aks-admins --query id -o tsv)
```

## 1 · State backend and GitHub identities (by hand)

The pipeline can't create the identities it logs in with, so this layer is applied by a person.

```bash
LOCATION=eastus2 infra/bootstrap/bootstrap.sh
export TF_VAR_tfstate_storage_account=$(awk -F'"' '/storage_account_name/{print $2}' infra/backend.hcl)

terraform -chdir=infra/identities init -backend-config=../backend.hcl
terraform -chdir=infra/identities apply
terraform -chdir=infra/identities output -raw github_variables_command | bash
gh variable set ADMIN_GROUP_OBJECT_ID -b "$TF_VAR_admin_group_object_id"
gh variable set AKS_NAME -b aks-ledger
gh variable set AKS_RESOURCE_GROUP -b rg-ledger-aks
```

Environments (Settings → Environments): `dev` without rules; `prod` with a required reviewer and deployment branches limited to `main`.

**Verify:** run **Actions → oidc-smoke** from `main` and approve the prod jobs; all six jobs log in with no secret. `az identity federated-credential list -g rg-ledger-identities --identity-name id-tf-apply -o table` shows the single `environment:prod` subject.

## 2 · Shared services (by hand the first time, then `infra.yml`)

```bash
terraform -chdir=infra/shared init -backend-config=../backend.hcl
terraform -chdir=infra/shared apply
terraform -chdir=infra/shared output -json github_variables \
  | jq -r 'to_entries[] | "gh variable set \(.key) -b \(.value)"' | bash
$(terraform -chdir=infra/shared output -raw secret_set_command)     # app secret, created by hand
```

**Verify:** the Key Vault uses Azure RBAC (no access policies); `az keyvault secret list --vault-name <kv> -o table` lists `ledger-signing-key`; the value appears in no file and no state.

## 3 · CI: first signed images

Merge a change under `apps/` (or run **ci** by hand on `main`). A pull request builds and scans but pushes nothing.

**Verify:** the run summary lists both `repo@sha256:` references, and the signature belongs to `ci.yml` on `main`:

```bash
cosign verify <acr>.azurecr.io/ledger-api@sha256:<digest> \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity https://github.com/<owner>/ledger-platform/.github/workflows/ci.yml@refs/heads/main
```

## 4 · Session up: cluster and platform

**Actions → infra → Run workflow → session = up**, then approve `prod` twice (cluster, then platform). The cluster layer can also be applied by hand (`terraform -chdir=infra/cluster init -backend-config=../backend.hcl && terraform -chdir=infra/cluster apply`), followed by **platform** run by hand.

**Verify:**

```bash
$(terraform -chdir=infra/cluster output -raw get_credentials_command)
kubectl get nodes -o wide                                # 1 × F4als_v7, Azure Linux
kubectl get pods -A                                      # Cilium, CSI, app routing, Kyverno, OTel, LGTM running
kubectl get validatingpolicies,imagevalidatingpolicies   # five policies
```

The platform run summary lists the ingress hosts `ledger-dev.<ip>.nip.io` and `ledger-prod.<ip>.nip.io`.

## 5 · Plain manifests (optional)

```bash
cd deploy/k8s
kustomize edit set image ledger-api=<acr>.azurecr.io/ledger-api@sha256:<digest>
kustomize edit set image ledger-web=<acr>.azurecr.io/ledger-web@sha256:<digest>
kubectl apply -k . && kubectl -n ledger-dev get pods,svc,ingress,networkpolicy
kubectl delete -k .                          # before the Helm release takes ledger-dev
```

## 6 · CD: dev → approval → prod

Run **cd** by hand with the digests and commit SHA from step 3; afterwards every merge triggers it after `ci`.

**Verify:** `prod` waits for review; after approval both `/api/health` endpoints report the same version and `"signing":"on"` (secret read from Key Vault through Workload Identity); `POST /api/transactions` returns a `signature`; `kubectl -n ledger-prod get secrets` shows only Helm release secrets; `helm history ledger -n ledger-prod` lists the revisions.

## 7 · Kyverno: Audit → Deny

`kubectl get policyreport -A` must be clean for the `ledger-*` namespaces. Then run **platform** with `kyverno_action = Deny`.

**Verify:** both pods are rejected, and a redeploy through **cd** is still admitted:

```bash
docker pull nginxinc/nginx-unprivileged:alpine && docker tag nginxinc/nginx-unprivileged:alpine <acr>.azurecr.io/unsigned:1
az acr login -n <acr> && docker push <acr>.azurecr.io/unsigned:1
kubectl -n ledger-dev run unsigned --image=<acr>.azurecr.io/unsigned@sha256:<digest>   # denied: verify-images
kubectl -n ledger-dev run hub --image=nginx:latest                                     # denied: registry and digest
```

## 8 · Observability

```bash
kubectl -n observability port-forward svc/lgtm 3000      # http://localhost:3000 (admin/admin)
for i in $(seq 20); do curl -s http://ledger-dev.<ip>.nip.io/api/transactions/00000000-0000-0000-0000-000000000000 >/dev/null; done
```

**Verify:** Tempo shows the `GET /api/transactions/{tx_id}` traces; Loki shows the "transaction not found" lines with the same `trace_id`; Prometheus has the `http_server_*` request metrics (the exact name depends on the semantic-conventions version).

## 9 · Infrastructure changes through `infra.yml`

Open a pull request that changes a tag in `infra/shared/variables.tf`.

**Verify:** the plan is posted as a PR comment; after the merge, `apply-shared` waits for the `prod` approval and applies the uploaded plan.

## End of session

**Actions → infra → session = down** (or `terraform -chdir=infra/cluster destroy`). Identities, ACR, Key Vault, images and secrets remain.

## Troubleshooting

Known failures and their diagnosis: [runbook](runbook.md). `scripts/diag.sh` collects the read-only state of GitHub, Azure, Terraform and the cluster into one file.
