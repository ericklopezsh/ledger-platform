# Layer 0 · GitHub OIDC identities (planned)

One user-assigned managed identity per job, each with a federated credential and the smallest role that job needs. GitHub exchanges its short-lived OIDC token for an Entra token: **no client secret anywhere**.

| Identity | Federated subject | Role | Scope |
|---|---|---|---|
| `id-tf-plan` | `repo:<owner>/ledger-platform:pull_request` | Reader + Storage Blob Data Reader | Subscription / state |
| `id-tf-apply` | `repo:<owner>/ledger-platform:environment:prod` | Contributor + User Access Administrator (conditioned) | Project RGs |
| `id-ci-push` | `repo:<owner>/ledger-platform:ref:refs/heads/main` | AcrPush | ACR |
| `id-cd-deploy` | `repo:<owner>/ledger-platform:environment:prod` | AKS RBAC Writer | `ledger-*` namespaces |

Resources: `azurerm_user_assigned_identity`, `azurerm_federated_identity_credential`, `azurerm_role_assignment`.

Drill: a subject that doesn't match the branch/environment → `AADSTS700213: No matching federated identity record found`.
