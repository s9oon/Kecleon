#!/usr/bin/env bash
set -euo pipefail

# Prints the allocator's external address (k3s: IP, EKS: hostname).
ip=$(kubectl get service agones-allocator -n agones-system -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
if [ -n "$ip" ]; then
  echo "$ip"
  exit 0
fi

host=$(kubectl get service agones-allocator -n agones-system -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
if [ -n "$host" ]; then
  echo "$host"
  exit 0
fi

echo "agones-allocator has no LoadBalancer address yet" >&2
exit 1
