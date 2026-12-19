TODO

Agones installs a default allocator certificate + CA. The default certificate has no
SAN for the address we connect to, so (per the Agones allocator-service docs) we
replace it using cert-manager:

- infra/cluster-issuer.yaml: ClusterIssuer "selfsigned"
- infra/allocator-tls.yaml:  Certificate "allocator-tls" — SAN is the allocator's
  LoadBalancer address (EXTERNAL_IP, filled in by scripts/configure-agones-tls.sh);
  cert-manager writes the new server cert/key + CA (ca.crt) into the allocator-tls
  Secret in agones-system

Clients verifying the allocator's certificate need the new CA. The same script
(per the docs' jq step) copies ca.crt into allocator-tls-ca, so that secret holds
the current trusted CA. scripts/generate-tls-files.sh extracts that CA and the
client cert/key for the CLI/curl allocation test.

The allocation client also presents its own certificate for mTLS:
allocator-client.default (tls.crt/tls.key) in the game namespace, allowlisted in
allocator-client-ca by the Agones chart.
