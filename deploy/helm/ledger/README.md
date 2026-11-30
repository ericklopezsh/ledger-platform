# deploy/helm/ledger · chart

**Status:** planned. The manifests from `deploy/k8s/` as one chart for both apps, so dev and prod differ only in values.

```
Chart.yaml
values.yaml            defaults (resources, probes, security context)
values-dev.yaml        host, LOG_LEVEL=DEBUG
values-prod.yaml       host, LOG_LEVEL=INFO
templates/
  _helpers.tpl
  api-*.yaml  web-*.yaml  serviceaccount.yaml
  configmap.yaml  ingress.yaml  networkpolicy.yaml
  secretproviderclass.yaml     Key Vault CSI (step 6)
```

## Key values

| Value | Example | Notes |
|---|---|---|
| `image.registry` | `acrledgerxxxx.azurecr.io` | From `ACR_NAME` |
| `api.image.digest` / `web.image.digest` | `sha256:…` | **Required** (`required` in the template): no tag-only deploys |
| `workloadIdentity.clientId` | `id-ledger-api` client ID | ServiceAccount annotation `azure.workload.identity/client-id` |
| `keyVault.name`, `keyVault.tenantId` | — | SecretProviderClass |
| `ingress.host` | — | App routing |

## Usage

```bash
helm template ledger . -f values-dev.yaml --set api.image.digest=sha256:… | less   # review
helm upgrade --install ledger . -n ledger-dev -f values-dev.yaml --set … --atomic --wait
helm history ledger -n ledger-dev && helm rollback ledger <rev> -n ledger-dev
```
