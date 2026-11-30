# Layer 0 · State backend

`bootstrap.sh` creates the storage account that holds every other layer's Terraform state. It is a script, not Terraform: the backend can't live in a state it hasn't created yet (chicken and egg), and nothing needs to track it.

| Resource | Settings | Why |
|---|---|---|
| `rg-ledger-tfstate` | Own resource group | Outlives every other layer |
| `stledgertf<hash>` | TLS 1.2, no public blobs, **no account keys** | Entra ID (RBAC) only: nothing to leak |
| Blob properties | Versioning + 7-day soft delete | Recover a corrupted or deleted state |
| `Storage Blob Data Contributor` | For the caller, on the account | Owner covers the management plane, not blob data |

The suffix is a hash of the subscription ID: stable across runs, so re-running is safe. State locking comes from the blob lease that `plan`/`apply` take.

```bash
LOCATION=eastus2 ./bootstrap.sh     # create (idempotent), writes ../backend.hcl
./bootstrap.sh destroy              # deletes the RG and every state in it
```
