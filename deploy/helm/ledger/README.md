# deploy/helm/ledger · chart (planned)

The manifests from `deploy/k8s/` as a chart, so dev and prod differ only in values.

```
Chart.yaml
values.yaml          # defaults
values-dev.yaml      # ns ledger-dev, 1 replica
values-prod.yaml     # ns ledger-prod
templates/
```

- `image.digest` is required: no `latest`, no mutable tags in a release.
- Review before applying: `helm template` / `helm diff upgrade`.
- Rollback: `helm rollback ledger <revision>`.
