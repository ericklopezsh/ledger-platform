# Runbook

How to diagnose what this platform can break. Method first, then the cases.

## Method

```mermaid
flowchart TD
  s["Symptom"] --> st["kubectl get pods -n ns<br/>status + restarts"]
  st --> ev["kubectl describe pod / get events<br/>read the last event"]
  ev --> lg["kubectl logs (--previous)"]
  lg --> cfg["config: image, env, probes, selectors"]
  cfg --> net["network: endpoints, NetworkPolicy, DNS"]
  net --> az["Azure side: role assignments, identities, quota"]
```

Collect everything at once with `scripts/diag.sh [github|azure|terraform|cluster|app]` (read-only, no secret values).

Read the event before changing anything: the same status (`ImagePullBackOff`) has several causes.

## Cases

| Symptom | Likely cause | Confirm with | Fix |
|---|---|---|---|
| `ImagePullBackOff`, event `401 Unauthorized` | Kubelet identity lost `AcrPull` | `az aks check-acr`; `az role assignment list --assignee <kubelet id>` | `terraform apply` in `cluster` (drift shows 1 to add) |
| `ImagePullBackOff`, event `manifest unknown` | Tag/digest doesn't exist | `az acr repository show --image ledger-api@<digest>` | Fix the digest in the release |
| Pod rejected, `admission webhook … denied` | Kyverno policy (unsigned, wrong registry, root, no limits) | Message names the policy; `kubectl get policyreport -A` | Fix the manifest or the signing step, never the policy |
| `verify-images` fails for a signed image | Kyverno can't read the ACR, or subject mismatch | Kyverno logs; `cosign verify` with the same issuer/subject | Check `id-kyverno` AcrPull + federated credential; subject must name `ci.yml@refs/heads/main` |
| `Running` but `0/1 Ready`, no traffic | Readiness probe failing (path/port) | `describe pod` → `Readiness probe failed` | Probe on `/health:8000` |
| Service has no endpoints | `selector` doesn't match pod labels, or wrong `targetPort` | `kubectl get endpoints`; compare labels | Align labels/ports |
| `OOMKilled`, `CrashLoopBackOff` | Memory limit too low | `describe pod` → `Last State: OOMKilled` | Raise the limit in values |
| `Pending` | Not enough CPU/memory on the single node | `describe pod` → `Insufficient memory` | Lower requests or remove an add-on; no quota for a second node |
| Pod `ContainerCreating`, CSI mount error | `id-ledger-api` lacks Key Vault role, or federated credential subject/issuer wrong | `describe pod` events; `az identity federated-credential list` | Role in `shared`; federated cred recreated with the cluster |
| web → api times out | NetworkPolicy, or wrong service DNS | `kubectl exec` + `curl api:8000/health`; list policies | Policy must allow `app=web` → `app=api:8000` |
| `kubectl`: `Forbidden` (but `az aks show` works) | Not in `ledger-aks-admins` | `az role assignment list --scope <cluster id>` | Azure resource ≠ Kubernetes API: Owner covers only the first |
| GitHub: `AADSTS700213 No matching federated identity record` | Subject mismatch (branch vs environment) | Job's `environment:` vs credential subject | Add the right subject; see [pipelines.md](pipelines.md#oidc-subjects) |
| Terraform `403` on state | Missing Blob Data role, or RBAC propagation (minutes) | `az role assignment list --scope <storage id>` | Wait, or assign the data-plane role |
| `plan` in PR: `Error acquiring the state lock` | Reader identity can't lease the blob | — | `-lock=false` in the plan-only job |
| Apply: quota exceeded | 4 vCPU limit (node count or size changed) | Error names family, usage, limit | Back to 1 × F4als_v7 |
| Helm release stuck `pending-upgrade` | Previous run killed mid-upgrade | `helm history ledger -n ns` | `helm rollback ledger <rev>` |
