# deploy/k8s · plain manifests

**Status:** code written, not applied yet. Applied with `kubectl apply -k` before any templating, to see every object once. Becomes the Helm chart afterwards.

## Files

```
namespace.yaml          ledger-dev (labels used by Kyverno and NetworkPolicy)
api-deployment.yaml     image by digest · ServiceAccount ledger-api · probes · limits
api-service.yaml        ClusterIP :8000
web-deployment.yaml     nginx unprivileged :8080
web-service.yaml        ClusterIP :8080
configmap.yaml          LOG_LEVEL, CORS_ORIGINS, OTEL_SDK_DISABLED, OTEL_EXPORTER_OTLP_ENDPOINT
ingress.yaml            app routing: / → web, /api → api (no rewrite: the api also serves its routes under /api)
networkpolicy.yaml      default deny · DNS · ingress controller → web:8080 and api:8000 · web → api:8000 · api → otel collector:4318
kustomization.yaml
```

## Pod spec contract (both apps)

| Field | Value | Enforced by |
|---|---|---|
| Image | `<acr>.azurecr.io/ledger-api@sha256:…` | Kyverno `disallow-latest-tag`, `verify-images` |
| `securityContext` | `runAsNonRoot`, api `runAsUser: 10001`, web `101` (nginx-unprivileged), `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem` + `emptyDir` on `/tmp`, drop `ALL`, seccomp `RuntimeDefault` | Kyverno `require-non-root` |
| Resources | api: 50m / 128Mi request, 256Mi limit; web: 10m / 32Mi, 64Mi | Kyverno `require-requests-limits` |
| Probes (api) | readiness + liveness `GET /health :8000` | — |
| Replicas | 1 (in-memory state) | — |

## Drills
Wrong `targetPort` → Service with no endpoints · readiness on `/healthz` → `Running` but `0/1 Ready` · limit 32Mi → `OOMKilled` · remove the web → api policy rule → timeouts. Diagnosis in the [runbook](../../docs/runbook.md).
