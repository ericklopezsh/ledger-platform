# Layer 2 · Shared services

**Lifecycle:** whole project. Survives every cluster recreation (images and secrets stay).

## v1 (before Key Vault)

| Resource | Settings |
|---|---|
| `rg-ledger-shared` | — |
| `acrledger<random>` | Basic, admin user disabled, public access (Premium needed to disable it) |

## Current

| Resource | Settings | Why |
|---|---|---|
| ACR | Same | — |
| `kv-ledger-<random>` | RBAC authorization (no access policies), soft delete + purge protection, public access | Secrets for the app |
| Role: group `ledger-aks-admins` → Key Vault Secrets Officer | Key Vault | Create the app secret **by hand** (`az keyvault secret set`), never in Terraform (it would be stored in state) |
| `id-ledger-api` | User-assigned identity + Key Vault Secrets User on the vault | The api pod's identity (Workload Identity) |
| `id-kyverno` | User-assigned identity + AcrPull on the ACR | Kyverno reads cosign signatures from the ACR |
| Role: `id-ci-push` → AcrPush | ACR | Principal ID read from the identities state |

The federated credentials for `id-ledger-api` and `id-kyverno` are **not** here: they bind to the cluster's OIDC issuer URL, which changes with every cluster, so they live in `cluster`.

## Outputs
`acr_id`, `acr_name`, `login_server`, `key_vault_id`, `key_vault_name`, `key_vault_uri`, `workload_identities` (map name → `{client_id, principal_id, id}`), `github_variables` (→ repository variables), `secret_set_command`.
