# platform/kyverno · admission policies

**Status:** planned. Installed by `platform.yml` with the official Helm chart into namespace `kyverno`. Policy rules and rationale: [docs/security.md](../../docs/security.md#admission-policies-kyverno).

```
values.yaml                         chart values: admission controller SA annotated with id-kyverno client ID
policies/
  verify-images.yaml                cosign keyless: issuer GitHub, subject ci.yml@refs/heads/main
  restrict-registries.yaml
  disallow-latest-tag.yaml
  require-non-root.yaml
  require-requests-limits.yaml
```

- Scope: namespaces labelled `ledger.platform/managed=true` (`ledger-dev`, `ledger-prod`). System namespaces are excluded.
- Rollout: `Audit` → read `kubectl get policyreport -A` → `Enforce`.
- Kyverno reads signatures from the ACR with its own Workload Identity (`id-kyverno`, AcrPull), not the kubelet's.

**Done when:** an image pushed by hand (unsigned) is rejected in `ledger-dev`; the same code shipped by `ci.yml` is admitted.
