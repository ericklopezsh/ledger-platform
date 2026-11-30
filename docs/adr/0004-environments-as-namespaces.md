# 0004 · Environments as namespaces on one cluster

**Status:** accepted

## Context
Production separates environments by cluster (often by subscription). The trial has a 4 vCPU quota: one node.

## Decision
`ledger-dev` and `ledger-prod` are namespaces on the same cluster, each with its own Helm release, GitHub environment and RBAC binding for `id-cd-deploy`.

## Consequences
- The promotion flow (same digest, approval gate) is real; the isolation is not: a noisy dev can starve prod, and a cluster-wide failure hits both.
- Namespace-scoped RBAC and NetworkPolicy still demonstrate least privilege.
- Moving to two clusters changes only the CD target, not the pipeline shape.
