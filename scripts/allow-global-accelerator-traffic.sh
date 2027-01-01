#!/usr/bin/env bash
set -euo pipefail

# Allows all Global Accelerator custom-routing traffic to the game-server
# subnets. Run this after `terraform apply` in terraform/cluster.
#
# Global Accelerator is a global API and its control-plane calls must use
# us-west-2, even though the accelerator's endpoints are in eu-west-1.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLUSTER_DIR="$REPO_ROOT/terraform/cluster"
GA_REGION="us-west-2"

ENDPOINT_GROUP_ARN="${ENDPOINT_GROUP_ARN:-$(terraform -chdir="$CLUSTER_DIR" output -raw global_accelerator_endpoint_group_arn)}"
SUBNETS_JSON="${SUBNETS_JSON:-$(terraform -chdir="$CLUSTER_DIR" output -json global_accelerator_subnet_ids)}"

if [ -z "$ENDPOINT_GROUP_ARN" ] || [ "$ENDPOINT_GROUP_ARN" = "null" ]; then
  echo "global_accelerator_endpoint_group_arn is empty. Apply terraform/cluster first." >&2
  exit 1
fi

echo "Allowing custom-routing traffic to $ENDPOINT_GROUP_ARN"

while IFS= read -r subnet; do
  echo "  subnet $subnet"
  aws globalaccelerator allow-custom-routing-traffic \
    --region "$GA_REGION" \
    --endpoint-group-arn "$ENDPOINT_GROUP_ARN" \
    --endpoint-id "$subnet" \
    --allow-all-traffic-to-endpoint
done < <(printf '%s' "$SUBNETS_JSON" | jq -r '.[]')

echo "Done. Traffic permission changes can take time to propagate."
