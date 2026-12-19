#!/usr/bin/env bash
set -euo pipefail

# Run from the repo root so the relative infra/... paths work.
cd "$(dirname "$0")/.."

# The allocator Service's external address. On k3s this is the node IP;
# on EKS it's a hostname, and the Certificate must use dnsNames instead of ipAddresses.
EXTERNAL_IP=$(kubectl get svc agones-allocator -n agones-system -o jsonpath='{.status.loadBalancer.ingress[0].ip}')

# ClusterIssuer: tells cert-manager it may sign certificates itself (self-signed).
kubectl apply -f infra/cluster-issuer.yaml

# allocator-tls.yaml contains ${EXTERNAL_IP}; sed fills that placeholder in.
# This creates a Certificate; cert-manager answers by writing a new
# server cert + key + CA into the allocator-tls Secret.
sed "s/\${EXTERNAL_IP}/$EXTERNAL_IP/g" infra/allocator-tls.yaml | kubectl apply -f -

# Wait until cert-manager has actually issued the certificate (ca.crt appears).
until CA=$(kubectl get secret allocator-tls -n agones-system -o jsonpath='{.data.ca\.crt}' 2>/dev/null) && [ -n "$CA" ]; do
  sleep 1
done

# Clients read the trusted CA from allocator-tls-ca, which still holds the old
# default CA. Copy the new CA into it (both values are base64 inside a Secret).
kubectl get secret allocator-tls-ca -n agones-system -o json | jq --arg ca "$CA" '.data["tls-ca.crt"]=$ca' | kubectl apply -f -

# Decode the CA to a file for the local allocation test (curl --cacert ca.crt).
echo "$CA" | base64 -d > ca.crt
