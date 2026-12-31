#!/usr/bin/env bash
# Copies the allocator CA from allocator-tls into allocator-tls-ca.
#
# WARNING: allocator-tls already exists with Agones's default certificate. If
# cert-manager has not issued the new Certificate yet, this copies the old CA.
# Wait until certificate/allocator-tls is Ready before running this.
set -euo pipefail

echo "WARNING: this copies the current allocator-tls ca.crt. Wait until certificate/allocator-tls is Ready, or you will copy the old CA." >&2

NAMESPACE=agones-system

TLS_CA_VALUE=$(kubectl get secret allocator-tls -n "$NAMESPACE" -o jsonpath='{.data.ca\.crt}')
[ -n "$TLS_CA_VALUE" ] || { echo "allocator-tls has no ca.crt" >&2; exit 1; }

kubectl patch secret allocator-tls-ca -n "$NAMESPACE" --type merge \
  -p "{\"data\":{\"tls-ca.crt\":\"${TLS_CA_VALUE}\"}}"
