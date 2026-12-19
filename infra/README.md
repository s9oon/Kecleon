TODO

Agones installs a default allocator certificate + CA. Our backend dials
agones-allocator.agones-system.svc.cluster.local, which the default cert doesn't
cover, so we replace it with cert-manager:

- cluster-issuer.yaml: ClusterIssuer "selfsigned"
- allocator-tls.yaml:  Certificate "allocator-tls" -> cert-manager writes a new
  server cert (tls.crt/tls.key) and its CA (ca.crt) into the allocator-tls Secret

The backend needs that new CA to verify the allocator's certificate. The old default
CA still sits in allocator-tls-ca; the docs' jq step copies the new ca.crt there for
clients that read that secret. Our backend reads ca.crt directly from allocator-tls,
so we skip that copy. <--- This skipping step is dependent on where backend is deployed in the cluster

Separately, the backend presents its own client certificate for mTLS:
allocator-client.default (tls.crt/tls.key), allowlisted in allocator-client-ca by the
Agones chart.

^ Hopefully this makes sense, because it barely does for me, JFL
