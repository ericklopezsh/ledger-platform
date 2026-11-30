# platform/kyverno · admission policies (planned)

Installed with Helm on the cluster (layer 4). Every policy starts in `Audit`, moves to `Enforce` once the reports are clean.

| Policy | Blocks |
|---|---|
| `verify-images` | Images not signed by our `ci.yml` (cosign keyless, GitHub OIDC issuer) |
| `restrict-registries` | Any registry other than our ACR |
| `disallow-latest-tag` | `:latest` or tag-only references |
| `require-non-root` | Containers that may run as root |
| `require-requests-limits` | Pods without CPU/memory requests and limits |
