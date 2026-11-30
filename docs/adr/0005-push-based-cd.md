# 0005 · Push-based CD with Helm instead of GitOps

**Status:** accepted

## Context
Two models: the pipeline pushes (`helm upgrade` from a runner) or the cluster pulls (Flux / Argo CD watch git). GitOps keeps the API server away from runners and self-heals drift; push is simpler and shows every step in one pipeline log.

## Decision
Push from `cd.yml` with `helm upgrade --install --atomic`, authenticated with OIDC as `id-cd-deploy` (namespace-scoped).

## Consequences
- One less component (no Flux/Argo controllers on a single small node).
- The cluster API must be reachable from GitHub runners: acceptable with Entra RBAC on a lab, not in a private cluster (that would need a self-hosted runner or GitOps).
- Drift inside the cluster is not corrected automatically; the next deploy overwrites it.
