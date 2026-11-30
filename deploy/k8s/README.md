# deploy/k8s · plain manifests (planned)

The app on AKS with `kubectl apply`, before any templating. Namespace `ledger-dev`.

| Object | Detail |
|---|---|
| `Deployment` api / web | Image **by digest** from the ACR, `runAsNonRoot`, requests/limits, rolling update (`maxSurge`) |
| Probes | readiness + liveness on `/health` (api) |
| `Service` | ClusterIP per app; `selector` must match pod labels |
| `ConfigMap` | `LOG_LEVEL`, `CORS_ORIGINS` |
| `Ingress` | App routing add-on: `/` → web, `/api` → api |
| `NetworkPolicy` | Only web → api:8000 |

Drills: wrong `targetPort` (Service with no endpoints) · readiness on a missing path (`Running`, `0/1 Ready`) · memory limit too low (`OOMKilled`).
