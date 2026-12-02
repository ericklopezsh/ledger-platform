# deploy/helm/ledger · chart

**Status:** code written, not applied yet. The manifests from `deploy/k8s/` as one chart for both apps, so dev and prod differ only in values.

```
Chart.yaml
values.yaml            defaults (resources, probes, security context)
values-dev.yaml        host, LOG_LEVEL=DEBUG
values-prod.yaml       host, LOG_LEVEL=INFO
templates/
  _helpers.tpl
  api-*.yaml  web-*.yaml  serviceaccount.yaml
  configmap.yaml  ingress.yaml  networkpolicy.yaml

```

The `SecretProviderClass` and the namespaces are **not** in the chart: `id-cd-deploy` has AKS RBAC Writer on two namespaces, which covers core and apps objects but not CRDs, and can't create namespaces. `platform.yml` creates them from [`platform/ledger/`](../../../platform/ledger/); the chart mounts `ledger-api-kv` by name.

```text```

## Key values

| Value | Example | Notes |
|---|---|---|
| `image.registry` | `acrledgerxxxx.azurecr.io` | From `ACR_NAME` |
| `api.image.digest` / `web.image.digest` | `sha256:…` | **Required** (`required` in the template): no tag-only deploys |
| `workloadIdentity.clientId` | `id-ledger-api` client ID | ServiceAccount annotation `azure.workload.identity/client-id` |
| `keyVault.secretProviderClass` | `ledger-api-kv` | Created by `platform.yml`; mounted only when `workloadIdentity.clientId` is set |
| `ingress.host` | `ledger-dev.<ip>.nip.io` | `cd.yml` reads the IP from ConfigMap `ingress-info` (written by `platform.yml`). Two host-less Ingresses on one controller would collide |

## Usage

```bash
helm template ledger . -f values-dev.yaml --set api.image.digest=sha256:… | less   # review
helm upgrade --install ledger . -n ledger-dev -f values-dev.yaml --set … --atomic --wait
helm history ledger -n ledger-dev && helm rollback ledger <rev> -n ledger-dev
```
