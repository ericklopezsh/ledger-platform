#!/usr/bin/env bash
# diag.sh: collect READ-ONLY diagnostics into one text file, to attach to an issue
# or a support request when something fails.
#
#   scripts/diag.sh                 everything that is reachable
#   scripts/diag.sh azure           resource groups, identities, roles, AKS, ACR, Key Vault, quota
#   scripts/diag.sh terraform       outputs + plan (no changes made) of shared and cluster
#   scripts/diag.sh cluster         nodes, pods, events, app namespaces, Helm, Kyverno, OTel
#   scripts/diag.sh github [RUN]    recent runs, failed log of RUN (default: last failed), vars, environments
#   scripts/diag.sh app             /api/health of dev and prod through the ingress
#
# Never prints secret values: no `get secret -o yaml`, no kubeconfig, no state file,
# no Key Vault secret values (names only). Resource IDs contain the subscription ID:
# blur it before posting the file anywhere public.

set -uo pipefail

area=${1:-all}
run_id=${2:-}
root=$(cd "$(dirname "$0")/.." && pwd)
case $area in azure|terraform|cluster|github|app|all) ;; *) sed -n '2,15p' "$0"; exit 1 ;; esac
out="$root/diag-${area}-$(date +%Y%m%d-%H%M%S).txt"

RG_IDS=rg-ledger-identities
RG_SHARED=rg-ledger-shared
RG_AKS=rg-ledger-aks
AKS=aks-ledger

section() { printf '\n\n==================== %s ====================\n' "$*"; }
# run "<command>": print it, run it, keep the first 200 lines, never stop on errors.
run() {
  printf '\n$ %s\n' "$1"
  timeout 120 bash -c "$1" 2>&1 | head -n 200
}
have() { command -v "$1" >/dev/null 2>&1; }

diag_azure() {
  section "AZURE · account"
  run "az account show --query '{subscription:name, user:user.name, tenant:tenantId}' -o table"

  section "AZURE · resource groups and resources (tag project=ledger)"
  run "az group list --query \"[?starts_with(name,'rg-ledger')].{name:name, state:properties.provisioningState}\" -o table"
  run "az resource list --tag project=ledger --query '[].{name:name, type:type, layer:tags.layer, rg:resourceGroup}' -o table"

  section "AZURE · GitHub identities: roles and federated subjects"
  for id in id-tf-plan id-tf-apply id-ci-push id-cd-deploy id-platform; do
    run "PID=\$(az identity show -g $RG_IDS -n $id --query principalId -o tsv) && echo $id principalId=\$PID && az role assignment list --assignee \$PID --all --query '[].{role:roleDefinitionName, scope:scope}' -o table"
    run "az identity federated-credential list -g $RG_IDS --identity-name $id --query '[].{name:name, subject:subject}' -o table"
  done

  section "AZURE · workload identities (pods)"
  for id in id-ledger-api id-kyverno; do
    run "PID=\$(az identity show -g $RG_SHARED -n $id --query principalId -o tsv) && echo $id principalId=\$PID && az role assignment list --assignee \$PID --all --query '[].{role:roleDefinitionName, scope:scope}' -o table"
    run "az identity federated-credential list -g $RG_SHARED --identity-name $id --query '[].{subject:subject, issuer:issuer}' -o table"
  done

  section "AZURE · AKS"
  run "az aks show -g $RG_AKS -n $AKS --query '{state:provisioningState, power:powerState.code, k8s:currentKubernetesVersion, plugin:networkProfile.networkPlugin, mode:networkProfile.networkPluginMode, dataplane:networkProfile.networkDataplane, oidc:oidcIssuerProfile.issuerUrl, workloadIdentity:securityProfile.workloadIdentity.enabled, localAccountsDisabled:disableLocalAccounts, webAppRouting:ingressProfile.webAppRouting.enabled}' -o yaml"
  run "az aks nodepool list -g $RG_AKS --cluster-name $AKS --query '[].{name:name, size:vmSize, count:count, state:provisioningState}' -o table"
  run "az role assignment list --scope \$(az aks show -g $RG_AKS -n $AKS --query id -o tsv) --query '[].{who:principalName, type:principalType, role:roleDefinitionName}' -o table"

  section "AZURE · ACR (last images)"
  run "ACR=\$(az acr list -g $RG_SHARED --query '[0].name' -o tsv) && echo acr=\$ACR && az acr repository list -n \$ACR -o table"
  run "ACR=\$(az acr list -g $RG_SHARED --query '[0].name' -o tsv) && for r in ledger-api ledger-web; do echo \"## \$r\"; az acr manifest list-metadata -r \$ACR -n \$r --orderby time_desc --top 5 --query '[].{digest:digest, tags:join(\`,\`, tags || \`[]\`), created:createdTime}' -o table; done"

  section "AZURE · Key Vault (secret NAMES only)"
  run "KV=\$(az keyvault list -g $RG_SHARED --query '[0].name' -o tsv) && echo kv=\$KV && az keyvault show -n \$KV --query '{rbac:properties.enableRbacAuthorization, purgeProtection:properties.enablePurgeProtection}' -o table && az keyvault secret list --vault-name \$KV --query '[].{name:name, enabled:attributes.enabled, updated:attributes.updated}' -o table"

  section "AZURE · vCPU quota in use (eastus2)"
  run "az vm list-usage -l eastus2 --query \"[?currentValue > \\\`0\\\`].{name:localName, used:currentValue, limit:limit}\" -o table"
}

diag_terraform() {
  for layer in identities shared cluster; do
    section "TERRAFORM · $layer"
    if [[ ! -f "$root/infra/$layer/.terraform/terraform.tfstate" ]]; then  # backend not initialised
      echo "(not initialised here: terraform -chdir=infra/$layer init -backend-config=../backend.hcl)"
      continue
    fi
    run "terraform -chdir=$root/infra/$layer output -no-color"
    [[ $layer == identities ]] && continue
    # -lock=false and -detailed-exitcode: 0 = no changes, 2 = changes (drift or pending code).
    run "terraform -chdir=$root/infra/$layer plan -lock=false -no-color -detailed-exitcode -compact-warnings | tail -60; echo exit=\${PIPESTATUS[0]}"
  done
}

diag_cluster() {
  if ! kubectl version --request-timeout=10s >/dev/null 2>&1; then
    section "CLUSTER"
    echo "kubectl can't reach a cluster. If the cluster exists:"
    echo "  \$(terraform -chdir=infra/cluster output -raw get_credentials_command)"
    run "kubectl version --request-timeout=10s"
    return
  fi

  section "CLUSTER · context and access"
  run "kubectl config current-context"
  run "kubectl auth whoami 2>/dev/null || true"

  section "CLUSTER · nodes"
  run "kubectl get nodes -o wide"
  run "kubectl top node"
  run "kubectl describe node | sed -n '/Allocated resources/,/Events/p'"

  section "CLUSTER · pods not Running/Completed"
  run "kubectl get pods -A -o wide | awk 'NR==1 || (\$4!=\"Running\" && \$4!=\"Completed\") || \$3 ~ /0\\//'"
  run "kubectl top pod -A --sort-by=memory | head -25"

  section "CLUSTER · last events"
  run "kubectl get events -A --sort-by=.lastTimestamp | tail -40"

  for ns in ledger-dev ledger-prod; do
    section "APP · $ns"
    run "kubectl get ns $ns --show-labels"
    run "kubectl -n $ns get deploy,rs,pods,svc,endpoints,ingress,networkpolicy,secretproviderclass,configmap -o wide"
    run "kubectl -n $ns get secrets"   # names/types only: expect sh.helm.release.* and nothing else
    run "kubectl -n $ns describe pods | sed -n '/^Name:/p;/^Status:/p;/State:/,/Restart Count/p;/Events:/,\$p' | tail -80"
    run "kubectl -n $ns logs deploy/api --tail=40"
    run "kubectl -n $ns logs deploy/api --previous --tail=40"
    run "helm history ledger -n $ns --max 5"
  done

  section "PLATFORM · Helm releases"
  run "helm list -A"

  section "PLATFORM · Kyverno"
  run "kubectl -n kyverno get pods"
  run "kubectl get validatingpolicies,imagevalidatingpolicies -o wide"
  run "kubectl get policyreport -A"
  run "kubectl -n kyverno get sa kyverno-admission-controller -o jsonpath='{.metadata.annotations}'; echo"
  run "kubectl -n kyverno logs deploy/kyverno-admission-controller --tail=200 | grep -iE 'error|fail|denied' | tail -30"

  section "PLATFORM · observability"
  run "kubectl -n observability get pods,svc"
  run "kubectl -n observability logs deploy/otel-collector --tail=30"

  section "PLATFORM · ingress (app routing)"
  run "kubectl -n app-routing-system get pods,svc"
  run "kubectl -n ledger-dev get configmap ingress-info -o jsonpath='{.data.ip}'; echo"

  section "PLATFORM · kube-system add-ons"
  run "kubectl -n kube-system get pods | grep -E 'NAME|cilium|secrets-store|workload-identity|coredns|metrics'"
}

diag_github() {
  have gh || { section "GITHUB"; echo "gh not installed"; return; }
  section "GITHUB · recent runs"
  run "gh run list --limit 15"
  if [[ -z $run_id ]]; then
    run_id=$(gh run list --status failure --limit 1 --json databaseId -q '.[0].databaseId' 2>/dev/null || true)
  fi
  if [[ -n $run_id ]]; then
    section "GITHUB · run $run_id"
    run "gh run view $run_id"
    run "gh run view $run_id --log-failed | tail -150"
  fi
  section "GITHUB · variables (IDs, not secrets) and environments"
  run "gh variable list"
  run "gh secret list"   # expected: empty
  run "gh api repos/{owner}/{repo}/environments --jq '.environments[] | {name, rules: [.protection_rules[].type]}'"
  run "gh repo view --json visibility,defaultBranchRef --jq '{visibility, default: .defaultBranchRef.name}'"
}

diag_app() {
  section "APP · health through the ingress"
  ip=$(kubectl -n ledger-dev get configmap ingress-info -o jsonpath='{.data.ip}' 2>/dev/null || true)
  if [[ -z $ip ]]; then echo "no ingress-info ConfigMap: platform.yml hasn't run on this cluster"; return; fi
  for env in dev prod; do
    run "curl -sS -m 10 -w '  HTTP %{http_code}\\n' http://ledger-$env.$ip.nip.io/api/health"
  done
}

{
  echo "ledger-platform diagnostics · area=$area · $(date -Is)"
  echo "git: $(git -C "$root" rev-parse --short HEAD 2>/dev/null) on $(git -C "$root" branch --show-current 2>/dev/null)"
  case $area in
    azure) diag_azure ;;
    terraform) diag_terraform ;;
    cluster) diag_cluster ;;
    github) diag_github ;;
    app) diag_app ;;
    all) diag_github; diag_azure; diag_cluster; diag_app ;;  # terraform is separate: slow, needs init
  esac
} > "$out" 2>&1

echo "Wrote $out ($(wc -l < "$out") lines)"
