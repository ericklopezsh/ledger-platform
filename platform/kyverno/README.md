# platform/kyverno · admission policies

**Status:** code written, not applied yet. Installed by `platform.yml` with the official Helm chart into namespace `kyverno`. Policy rules and rationale: [docs/security.md](../../docs/security.md#admission-policies-kyverno).

```
values.yaml                         chart values: admission controller SA + pod label for Workload Identity (id-kyverno)
policies/                           policies.kyverno.io/v1 (CEL). ClusterPolicy is deprecated since Kyverno 1.17+
  verify-images.yaml                ImageValidatingPolicy: cosign keyless, issuer GitHub, subject ci.yml@refs/heads/main
  restrict-registries.yaml
  disallow-latest-tag.yaml
  require-non-root.yaml
  require-requests-limits.yaml
```

- Scope: namespaces labelled `ledger.platform/managed=true` (`ledger-dev`, `ledger-prod`). System namespaces are excluded.
- Rollout: `verify-images` and `restrict-registries` start in `Audit` → read `kubectl get policyreport -A` → run `platform.yml` with `kyverno_action=Deny` (or set the repo variable `KYVERNO_ACTION=Deny`). The other three are `Deny` from the start.
- Templated with `envsubst` in `platform.yml`: `ACR_LOGIN_SERVER`, `GITHUB_REPOSITORY`, `KYVERNO_ACTION`. Chart version pinned in [`../versions.env`](../versions.env).
- Kyverno reads signatures from the ACR with its own Workload Identity (`id-kyverno`, AcrPull), not the kubelet's.

**Done when:** an image pushed by hand (unsigned) is rejected in `ledger-dev`; the same code shipped by `ci.yml` is admitted.
