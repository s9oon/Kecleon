#!/usr/bin/env bash
set -euo pipefail

# Full allocator TLS setup:
#   - apply the cluster issuer
#   - wait for the Agones allocator LoadBalancer hostname
#   - apply the allocator Certificate
#   - wait for cert-manager to issue it
#   - copy the issued CA into allocator-tls-ca
#
# Run this after cert-manager and Agones are installed.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AGONES_NAMESPACE="agones-system"
CERT_MANAGER_NAMESPACE="cert-manager"

echo "Using Kubernetes context: $(kubectl config current-context)"

if ! kubectl get service agones-allocator -n "$AGONES_NAMESPACE" >/dev/null 2>&1; then
  echo "agones-allocator was not found in $AGONES_NAMESPACE. Install Agones first." >&2
  exit 1
fi

echo "Waiting for the cert-manager webhook..."
kubectl -n "$CERT_MANAGER_NAMESPACE" wait deployment/cert-manager-webhook \
  --for=condition=Available --timeout=180s

echo "Applying the ClusterIssuer..."
kubectl apply -f "$REPO_ROOT/terraform/platform/cluster-issuer.yaml"

echo "Waiting for the allocator LoadBalancer hostname..."
ALLOCATOR_HOSTNAME=""
for _ in $(seq 1 60); do
  ALLOCATOR_HOSTNAME="$(kubectl get service agones-allocator -n "$AGONES_NAMESPACE" \
    -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || true)"
  if [ -n "$ALLOCATOR_HOSTNAME" ]; then
    break
  fi
  sleep 5
done

if [ -z "$ALLOCATOR_HOSTNAME" ]; then
  echo "agones-allocator still has no LoadBalancer hostname." >&2
  exit 1
fi

echo "Allocator hostname: $ALLOCATOR_HOSTNAME"

echo "Applying the allocator Certificate..."
sed "s|\${ALLOCATOR_HOSTNAME}|$ALLOCATOR_HOSTNAME|g" \
  "$REPO_ROOT/terraform/platform/allocator-tls.yaml" \
  | kubectl apply -f -

echo "Waiting for cert-manager to issue the certificate..."
kubectl wait certificate/allocator-tls -n "$AGONES_NAMESPACE" \
  --for=condition=Ready --timeout=300s

bash "$REPO_ROOT/scripts/configure-agones-tls.sh"
