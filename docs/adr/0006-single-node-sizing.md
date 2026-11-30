# 0006 · One F4als_v7 node, recreated every session

**Status:** accepted (supersedes the 1 × F2als_v7 node of the first cluster)

## Context
The trial quota is 4 vCPU. The first cluster used one 2 vCPU / 4 GiB node so a surge node could fit during upgrades. With Cilium, the CSI driver, ingress, Kyverno, the OTel Collector, LGTM and the app, 4 GiB is not enough.

## Decision
One `Standard_F4als_v7` (4 vCPU, 8 GiB) system node that also runs workloads. No upgrades in place: the cluster is destroyed and recreated each session.

## Consequences
- Uses the whole quota: an in-place upgrade (surge node) or a second node is impossible.
- Requests must be small and explicit; `Pending` with `Insufficient memory` is the expected failure.
- Production shape (system pool with `CriticalAddonsOnly` + autoscaled user pools across zones) is documented, not built.
