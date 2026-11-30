# deploy/k8s · plain manifests

**Status:** planned. Applied with `kubectl apply -k` before any templating, to see every object once. Becomes the Helm chart afterwards.

## Files

```
namespace.yaml          ledger-dev (labels used by Kyverno and NetworkPolicy)
api-deployment.yaml     image by digest · ServiceAccount ledger-api · probes · limits
api-service.yaml        ClusterIP :8000
web-deployment.yaml     nginx unprivileged :8080
web-service.yaml        ClusterIP :8080
configmap.yaml          LOG_LEVEL, CORS_ORIGINS, OTEL_EXPORTER_OTLP_ENDPOINT
ingress.yaml            app routing: / → web, /api → api
networkpolicy.yaml      default deny · web → api:8000 · ingress → web · api → otel collector
kustomization.yaml
```

## Pod spec contract (both apps)

| Field | Value | Enforced by |
|---|---|---|
| Image | `<acr>.azurecr.io/ledger-api@sha256:…` | Kyverno `disallow-latest-tag`, `verify-images` |
| `securityContext` | `runAsNonRoot`, `runAsUser: 10001`, `allowPrivilegeEscalation: false`, drop `ALL` | Kyverno `require-non-root` |
| Resources | api: 50m / 128Mi request, 256Mi limit; web: 10m / 32Mi, 64Mi | Kyverno `require-requests-limits` |
| Probes (api) | readiness + liveness `GET /health :8000` | — |
| Replicas | 1 (in-memory state) | — |

## Drills
Wrong `targetPort` → Service with no endpoints · readiness on `/healthz` → `Running` but `0/1 Ready` · limit 32Mi → `OOMKilled` · remove the web → api policy rule → timeouts. Diagnosis in the [runbook](../../docs/runbook.md).
