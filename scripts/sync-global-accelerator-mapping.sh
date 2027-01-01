#!/usr/bin/env bash
set -euo pipefail

# Pulls the Global Accelerator custom-routing port mappings and publishes them
# as a ConfigMap for the backend.
#
# ConfigMap contents:
#   mapping.json.gz  {"<private-ip>:<host-port>": "<accelerator-port>"}
#   accelerator-dns  the accelerator DNS name
#   accelerator-arn  the accelerator ARN
#
# The mapping is static per subnet. Re-run this only after adding/removing
# subnets or changing the listener/destination port ranges.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLUSTER_DIR="$REPO_ROOT/terraform/cluster"
GA_REGION="us-west-2"

NAMESPACE="${NAMESPACE:-default}"
CONFIGMAP_NAME="${CONFIGMAP_NAME:-kecleon-global-accelerator-mapping}"

ACCELERATOR_ARN="${ACCELERATOR_ARN:-$(terraform -chdir="$CLUSTER_DIR" output -raw global_accelerator_arn)}"
ACCELERATOR_DNS="${ACCELERATOR_DNS:-$(terraform -chdir="$CLUSTER_DIR" output -raw global_accelerator_dns)}"

if [ -z "$ACCELERATOR_ARN" ] || [ "$ACCELERATOR_ARN" = "null" ]; then
  echo "global_accelerator_arn is empty. Apply terraform/cluster first." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

aws globalaccelerator list-custom-routing-port-mappings \
  --region "$GA_REGION" \
  --accelerator-arn "$ACCELERATOR_ARN" \
  --output json > "$TMP_DIR/port-mappings.json"

MAPPING_COUNT="$(jq '[.PortMappings[] | select(.DestinationTrafficState == "ALLOW")] | length' "$TMP_DIR/port-mappings.json")"
if [ "$MAPPING_COUNT" -eq 0 ]; then
  echo "No allowed port mappings found. Run allow-global-accelerator-traffic.sh first and wait for propagation." >&2
  exit 1
fi

jq -c '.PortMappings[] | select(.DestinationTrafficState == "ALLOW")
  | {key: "\(.DestinationSocketAddress.IpAddress):\(.DestinationSocketAddress.Port)", value: (.AcceleratorPort | tostring)}' \
  "$TMP_DIR/port-mappings.json" \
  | jq -s 'from_entries' > "$TMP_DIR/mapping.json"

gzip -c "$TMP_DIR/mapping.json" > "$TMP_DIR/mapping.json.gz"

kubectl create configmap "$CONFIGMAP_NAME" -n "$NAMESPACE" \
  --from-file=mapping.json.gz="$TMP_DIR/mapping.json.gz" \
  --from-literal=accelerator-dns="$ACCELERATOR_DNS" \
  --from-literal=accelerator-arn="$ACCELERATOR_ARN" \
  --dry-run=client -o yaml \
  | kubectl apply -f -

echo "Published $MAPPING_COUNT mappings to ConfigMap $NAMESPACE/$CONFIGMAP_NAME."
