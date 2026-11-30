# 0001 · One Terraform state per layer

**Status:** accepted

## Context
The ACR must survive the whole project (images live there); the cluster is created and destroyed every session to stay inside a trial budget. In production the same split appears along ownership: network, shared services and clusters belong to different teams and change at different speeds.

## Decision
One root module and one state per layer (`bootstrap`, `identities`, `shared`, `cluster`), all in one keyless storage account. Upper layers read lower ones through `terraform_remote_state`; never the reverse.

## Consequences
- `terraform destroy` on the cluster cannot touch the registry.
- Smaller blast radius and faster plans per layer; locks are per state.
- Coupling through outputs: renaming an output in `shared` breaks `cluster`. Outputs are treated as an interface.
