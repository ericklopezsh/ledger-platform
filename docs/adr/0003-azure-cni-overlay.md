# 0003 · Azure CNI Overlay for pod networking

**Status:** accepted

## Context
Classic Azure CNI gives every pod a VNet IP, so subnets must be sized for max pods × nodes and the address plan shared with other VNets fills up fast. Kubenet is being retired.

## Decision
Azure CNI Overlay: nodes take IPs from `snet-nodes` (`10.110.1.0/24`), pods from a private overlay (`10.244.0.0/16`), services from `10.0.0.0/16`. None of the three ranges overlap a routed VNet.

## Consequences
- A /24 is enough for the nodes of a cluster with thousands of pods.
- Pods are not directly reachable from outside the cluster; egress is NATed to the node IP. Ingress goes through a Service / Ingress.
- Network policies work (and Cilium dataplane is an option later).
