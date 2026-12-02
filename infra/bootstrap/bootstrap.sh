#!/usr/bin/env bash
# Layer 0 · Bootstrap the Terraform state backend with plain `az` commands.
#
# What it creates:
#   rg-ledger-tfstate          resource group, never destroyed with the other layers
#   stledgertf<suffix>         storage account: no public blobs, no account keys, versioning on
#   tfstate                    blob container, one blob (key) per Terraform root
#   Storage Blob Data Contributor for the caller on the account (data plane access)
# and writes infra/backend.hcl (git-ignored), shared by every Terraform root.
#
# Usage:
#   LOCATION=<region> ./bootstrap.sh          create (safe to re-run)
#   ./bootstrap.sh destroy                    delete everything it created
#
# Why a script is a valid "standard": the backend has its own lifecycle and
# nothing needs to track it, so no state file is needed. Microsoft's own
# Terraform docs bootstrap the backend this way.

set -euo pipefail   # stop on errors, unset vars and failed pipes

RG="rg-ledger-tfstate"
CONTAINER="tfstate"
TAGS=(project=ledger layer=bootstrap managed-by=az-script)
BACKEND_FILE="$(cd "$(dirname "$0")/.." && pwd)/backend.hcl"

# Storage account names are GLOBALLY unique (3-24 lowercase letters/digits).
# A hash of the subscription ID gives a suffix that is unique to this account
# but the same on every run, so re-running the script finds the same account.
SUB_ID="$(az account show --query id -o tsv)"
SUFFIX="$(printf '%s' "$SUB_ID" | sha256sum | cut -c1-6)"
SA="stledgertf${SUFFIX}"

if [[ "${1:-}" == "destroy" ]]; then
  echo "This deletes $RG and ALL Terraform state inside $SA."
  read -rp "Type the resource group name to confirm: " answer
  [[ "$answer" == "$RG" ]] || { echo "Aborted."; exit 1; }
  # Deleting the RG deletes everything in it (that's why it's its own RG).
  az group delete --name "$RG" --yes
  rm -f "$BACKEND_FILE"
  echo "Deleted."
  exit 0
fi

LOCATION="${LOCATION:?set LOCATION first, e.g. LOCATION=eastus2 ./bootstrap.sh}"
echo "Subscription: $SUB_ID"
echo "Creating $RG / $SA / $CONTAINER in $LOCATION"

# 1. Resource group. `create` on an existing RG just updates it (idempotent).
#    Its location only says where the RG metadata lives.
az group create \
  --name "$RG" \
  --location "$LOCATION" \
  --tags "${TAGS[@]}" \
  --output none

# 2. Storage account, hardened:
#    --allow-blob-public-access false  no anonymous reads, ever
#    --allow-shared-key-access false   no account keys: only Entra ID (RBAC)
#    --min-tls-version / --https-only  no old TLS, no plain HTTP
az storage account create \
  --name "$SA" \
  --resource-group "$RG" \
  --location "$LOCATION" \
  --sku Standard_LRS \
  --kind StorageV2 \
  --min-tls-version TLS1_2 \
  --https-only true \
  --allow-blob-public-access false \
  --allow-shared-key-access false \
  --tags "${TAGS[@]}" \
  --output none

# 3. Versioning + soft delete: a corrupted or deleted state can be restored.
az storage account blob-service-properties update \
  --account-name "$SA" \
  --resource-group "$RG" \
  --enable-versioning true \
  --enable-delete-retention true \
  --delete-retention-days 7 \
  --enable-container-delete-retention true \
  --container-delete-retention-days 7 \
  --output none

# 4. Container. `container-rm` goes through the MANAGEMENT plane (ARM), where
#    being Owner of the subscription is enough. `az storage container create`
#    would go through the DATA plane and need the role from step 5 first.
az storage container-rm create \
  --storage-account "$SA" \
  --resource-group "$RG" \
  --name "$CONTAINER" \
  --public-access off \
  --output none

# 5. Data plane access for the caller. Owner manages the account, but reading and
#    writing blobs needs a data role (management plane vs data plane).
SA_ID="$(az storage account show --name "$SA" --resource-group "$RG" --query id -o tsv)"
ME="$(az ad signed-in-user show --query id -o tsv)"
ROLE="Storage Blob Data Contributor"

existing="$(az role assignment list --assignee "$ME" --role "$ROLE" --scope "$SA_ID" --query 'length(@)' -o tsv)"
if [[ "$existing" == "0" ]]; then
  az role assignment create \
    --assignee-object-id "$ME" \
    --assignee-principal-type User \
    --role "$ROLE" \
    --scope "$SA_ID" \
    --output none
  echo "Role assigned. RBAC can take a few minutes to propagate (403 until then)."
fi

# 6. Shared backend config for every root. Each root sets only its own `key`.
#    No secrets here: names only. Auth is your `az login` session.
cat > "$BACKEND_FILE" <<EOF
resource_group_name  = "$RG"
storage_account_name = "$SA"
container_name       = "$CONTAINER"
use_azuread_auth     = true
EOF

echo
echo "Done. Wrote $BACKEND_FILE:"
cat "$BACKEND_FILE"
echo
echo "Check with:"
echo "  az storage account show -n $SA -g $RG --query '{tls:minimumTlsVersion, sharedKey:allowSharedKeyAccess, publicBlobs:allowBlobPublicAccess}'"
echo "  az storage blob list --account-name $SA -c $CONTAINER --auth-mode login -o table"
