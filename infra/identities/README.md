# Layer 0 · GitHub OIDC identities

**Status:** written, not applied yet · **Applied by:** a human, once (the pipeline can't create the identity it logs in with).

One user-assigned managed identity per pipeline job, each with federated credentials and the smallest role it needs. GitHub's short-lived OIDC token is exchanged for an Entra token: **no client secret anywhere**. Why: [ADR 0002](../../docs/adr/0002-oidc-over-stored-secrets.md).

## Resources

| Resource | Count | Notes |
|---|---|---|
| `azurerm_resource_group` `rg-ledger-identities` | 1 | Outlives every other layer except bootstrap |
| `azurerm_user_assigned_identity` | 5 | `id-tf-plan`, `id-tf-apply`, `id-ci-push`, `id-cd-deploy`, `id-platform` |
| `azurerm_federated_identity_credential` | 7 | Subjects in [pipelines.md](../../docs/pipelines.md#oidc-subjects), issuer `https://token.actions.githubusercontent.com`, audience `api://AzureADTokenExchange` |
| `azurerm_role_assignment` | 5 | Subscription and state-account scoped roles (below) |

## Roles assigned here

| Identity | Role | Scope |
|---|---|---|
| `id-tf-plan` | Reader | Subscription |
| `id-tf-plan` | Storage Blob Data Reader | State storage account |
| `id-tf-apply` | Contributor | Subscription |
| `id-tf-apply` | Role Based Access Control Administrator, **conditioned** to AcrPull, AcrPush, Key Vault Secrets User, Key Vault Secrets Officer, Network Contributor, AKS RBAC Writer, AKS RBAC Cluster Admin, AKS Cluster User Role | Subscription |
| `id-tf-apply` | Storage Blob Data Contributor | State storage account |

Roles on resources that belong to upper layers (AcrPush on the ACR, namespace roles on the cluster) are assigned **in those layers**, reading these identities' principal IDs from this state.

## Inputs / outputs

| Inputs | `github_owner`, `github_owner_id`, `github_repo` (`ledger-platform`), `github_repo_id`, `tfstate_storage_account` |
|---|---|
| Outputs | `client_ids` (map, → GitHub variables `AZURE_CLIENT_ID_*`), `principal_ids` (map, → read by `shared` and `cluster`) |

## Drill
Change a subject to `refs/heads/dev` → the job fails with `AADSTS700213: No matching federated identity record found`. Read the claim GitHub sent, fix the subject.

## Apply (by hand, once)

```bash
export TF_VAR_github_owner=<owner>
read TF_VAR_github_owner_id TF_VAR_github_repo_id < <(gh api repos/$TF_VAR_github_owner/ledger-platform --jq '"\(.owner.id) \(.id)"') && export TF_VAR_github_owner_id TF_VAR_github_repo_id
export TF_VAR_tfstate_storage_account=$(awk -F'"' '/storage_account_name/{print $2}' infra/backend.hcl)
terraform -chdir=infra/identities init -backend-config=../backend.hcl
terraform -chdir=infra/identities apply
terraform -chdir=infra/identities output -raw github_variables_command   # gh variable set ...
```

Then create GitHub environments `dev` and `prod` (prod: required reviewer, `main` only) and run the `oidc-smoke` workflow from `main`. Every job green = step 1 done.
