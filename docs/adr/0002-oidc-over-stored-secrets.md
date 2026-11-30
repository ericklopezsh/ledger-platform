# 0002 · OIDC federation instead of stored credentials

**Status:** accepted

## Context
A service principal secret in GitHub must be rotated, can leak through logs or a compromised workflow, and usually ends up with more permission than any single job needs.

## Decision
GitHub Actions authenticates with OIDC: a federated credential on a user-assigned managed identity trusts a specific subject (`pull_request`, `ref:refs/heads/main`, `environment:prod`). One identity per job with the minimum role. Inside Azure, managed identities (kubelet `AcrPull`); inside the cluster, Workload Identity for Key Vault. No local accounts on AKS, no admin user on the ACR, no account keys on the state storage.

## Consequences
- Nothing to rotate or leak; tokens live minutes.
- A PR from a fork can only get the read-only identity.
- Subject mismatches fail loudly (`AADSTS700213`) and are the main thing to debug.
