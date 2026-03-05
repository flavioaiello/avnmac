#!/usr/bin/env bash
#
# deploy.sh – Deploy AVNM Security Admin Rules for a specific tenant
#
# Usage:
#   ./scripts/deploy.sh -t <tenant> -g <resource-group> -l <location> [-r <extra-regions>] [-m <mgmt-group>] [-p <bicepparam-file>] [-w]
#
# Examples:
#   # Dry-run (what-if preview only)
#   ./scripts/deploy.sh -t tenant-a -g rg-avnm-tenant-a -l switzerlandnorth -w
#
#   # Deploy single tenant
#   ./scripts/deploy.sh -t tenant-a -g rg-avnm-tenant-a -l switzerlandnorth -m tenant-a-landingzones
#
#   # Multi-region commit
#   ./scripts/deploy.sh -t tenant-a -g rg-avnm-tenant-a -l switzerlandnorth -r "westeurope" -m tenant-a-landingzones
#
#   # Use legacy single-tenant mode (no -t flag, explicit -p)
#   ./scripts/deploy.sh -g rg-avnm -l switzerlandnorth -p infra/bicep/main.bicepparam
#
# This script:
#   1. Creates the resource group (if needed)
#   2. Optionally runs a what-if preview (with -w flag)
#   3. Deploys the Bicep template (Network Manager, groups, config, rules)
#   4. Optionally deploys the dynamic group Azure Policy at management group scope
#   5. Commits (deploys) the Security Admin Configuration to target region(s)
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${SCRIPT_DIR}/.."
BICEP_DIR="${REPO_ROOT}/infra/bicep"
PARAM_FILE=""

# ── Parse arguments ──
usage() {
  echo "Usage: $0 -g <resource-group> -l <location> [-t <tenant>] [-r <extra-regions>] [-m <mgmt-group>] [-p <bicepparam-file>] [-w]"
  echo ""
  echo "  -t  Tenant name (uses tenants/<tenant>/compiled.bicepparam)"
  echo "  -g  Resource group for the Network Manager resource"
  echo "  -l  Primary region (also the commit target)"
  echo "  -r  Additional regions to commit to (comma-separated)"
  echo "  -m  Management group ID for dynamic-group Azure Policy deployment"
  echo "  -p  Path to .bicepparam file (overrides -t)"
  echo "  -w  What-if mode: preview changes without deploying"
  exit 1
}

TENANT=""
RESOURCE_GROUP=""
LOCATION=""
EXTRA_REGIONS=""
MGMT_GROUP=""
WHAT_IF=false

while getopts "t:g:l:r:m:p:w" opt; do
  case $opt in
    t) TENANT="$OPTARG" ;;
    g) RESOURCE_GROUP="$OPTARG" ;;
    l) LOCATION="$OPTARG" ;;
    r) EXTRA_REGIONS="$OPTARG" ;;
    m) MGMT_GROUP="$OPTARG" ;;
    p) PARAM_FILE="$OPTARG" ;;
    w) WHAT_IF=true ;;
    *) usage ;;
  esac
done

[[ -z "$RESOURCE_GROUP" || -z "$LOCATION" ]] && usage

# Resolve parameter file: explicit -p takes precedence, otherwise derive from tenant
if [[ -z "$PARAM_FILE" ]]; then
  if [[ -n "$TENANT" ]]; then
    PARAM_FILE="${REPO_ROOT}/tenants/${TENANT}/compiled.bicepparam"
  else
    PARAM_FILE="${BICEP_DIR}/main.bicepparam"
  fi
fi

if [[ ! -f "$PARAM_FILE" ]]; then
  echo "ERROR: Parameter file not found: ${PARAM_FILE}" >&2
  if [[ -n "$TENANT" ]]; then
    echo "  Run: python3 scripts/compile.py ${TENANT}" >&2
  fi
  exit 1
fi

# Build the full list of target regions
ALL_REGIONS="$LOCATION"
if [[ -n "$EXTRA_REGIONS" ]]; then
  ALL_REGIONS="${LOCATION},${EXTRA_REGIONS}"
fi

# Convert comma list to space-separated for az cli
TARGET_LOCATIONS=$(echo "$ALL_REGIONS" | tr ',' ' ')

echo "── Configuration ──"
[[ -n "$TENANT" ]] && echo "  Tenant          : ${TENANT}"
echo "  Resource Group  : ${RESOURCE_GROUP}"
echo "  Primary Region  : ${LOCATION}"
echo "  Commit Regions  : ${ALL_REGIONS}"
echo "  Parameters      : ${PARAM_FILE}"
echo "  What-If Mode    : ${WHAT_IF}"
[[ -n "$MGMT_GROUP" ]] && echo "  Mgmt Group (Policy) : ${MGMT_GROUP}"
echo ""

# ── Step 1: Ensure resource group exists ──
echo "► Creating resource group '${RESOURCE_GROUP}' (if it doesn't exist)..."
az group create \
  --name "$RESOURCE_GROUP" \
  --location "$LOCATION" \
  --output none

# ── Step 2 (what-if): Preview changes without deploying ──
if [[ "$WHAT_IF" == true ]]; then
  echo "► Running what-if preview..."
  az deployment group what-if \
    --resource-group "$RESOURCE_GROUP" \
    --template-file "${BICEP_DIR}/main.bicep" \
    --parameters "${PARAM_FILE}"
  echo ""
  echo "✔ What-if preview complete. No changes were deployed."
  exit 0
fi

# ── Step 3: Deploy Bicep template ──
echo "► Deploying Bicep template..."
DEPLOY_OUTPUT=$(az deployment group create \
  --resource-group "$RESOURCE_GROUP" \
  --template-file "${BICEP_DIR}/main.bicep" \
  --parameters "${PARAM_FILE}" \
  --query "properties.outputs" \
  --output json)

echo "  Deployment succeeded."

# Extract outputs
NM_ID=$(echo "$DEPLOY_OUTPUT" | jq -r '.networkManagerId.value')
SAC_ID=$(echo "$DEPLOY_OUTPUT" | jq -r '.securityAdminConfigId.value')
NG_IDS=$(echo "$DEPLOY_OUTPUT" | jq -r '.networkGroupIds.value[]')
NM_NAME=$(echo "$NM_ID" | sed 's|.*/networkManagers/||')

echo "  Network Manager ID         : ${NM_ID}"
echo "  Security Admin Config ID   : ${SAC_ID}"
echo "  Network Group IDs:"
echo "$NG_IDS" | sed 's/^/    /'
echo ""

# ── Step 4 (optional): Deploy dynamic group policy at MG scope ──
# Each network group gets a DISTINCT policy condition:
#   ng-all-vnets → match all VNets (type == Microsoft.Network/virtualNetworks)
#   ng-prod      → match VNets tagged with environment=prod
#   ng-nonprod   → match VNets tagged with environment != prod
if [[ -n "$MGMT_GROUP" ]]; then
  echo "► Deploying dynamic-group Azure Policy at management group '${MGMT_GROUP}'..."

  for NG_ID in $NG_IDS; do
    NG_SHORT=$(echo "$NG_ID" | sed 's|.*/networkGroups/||')
    echo "  → Network group: ${NG_SHORT}"

    # Determine the correct policy condition per group
    case "$NG_SHORT" in
      ng-all-vnets)
        CONDITION='{"field": "type", "equals": "Microsoft.Network/virtualNetworks"}'
        ;;
      ng-prod)
        CONDITION='{"allOf": [{"field": "type", "equals": "Microsoft.Network/virtualNetworks"}, {"field": "tags['\''environment'\'']", "equals": "prod"}]}'
        ;;
      ng-nonprod)
        CONDITION='{"allOf": [{"field": "type", "equals": "Microsoft.Network/virtualNetworks"}, {"field": "tags['\''environment'\'']", "notEquals": "prod"}]}'
        ;;
      *)
        # Default: match all VNets
        CONDITION='{"field": "type", "equals": "Microsoft.Network/virtualNetworks"}'
        ;;
    esac

    az deployment mg create \
      --management-group-id "$MGMT_GROUP" \
      --location "$LOCATION" \
      --template-file "${BICEP_DIR}/modules/dynamicGroupPolicy.bicep" \
      --parameters \
        networkGroupId="$NG_ID" \
        policyDisplayName="AVNM: auto-add VNets to ${NG_SHORT}" \
        conditionExpression="$CONDITION" \
      --output none
  done
  echo "  Dynamic group policies deployed."
  echo ""
fi

# ── Step 5: Commit (deploy) the Security Admin Configuration ──
echo "► Committing Security Admin Configuration to region(s): ${ALL_REGIONS}..."
az network manager post-commit \
  --network-manager-name "$NM_NAME" \
  --resource-group "$RESOURCE_GROUP" \
  --commit-type "SecurityAdmin" \
  --configuration-ids "$SAC_ID" \
  --target-locations $TARGET_LOCATIONS \
  --output none

echo ""
echo "✔ Deployment complete."
echo "  Security Admin rules are being applied (eventual consistency – allow a few minutes)."
echo ""
echo "  To verify, run:"
echo "    az network manager list-deploy-status \\"
echo "      --network-manager-name ${NM_NAME} \\"
echo "      --resource-group ${RESOURCE_GROUP} \\"
echo "      --deployment-types SecurityAdmin \\"
echo "      --regions ${ALL_REGIONS}"
