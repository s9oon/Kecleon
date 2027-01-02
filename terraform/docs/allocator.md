# Allocator

The allocator is the Agones service the backend calls to reserve a Ready
GameServer for a match. It doesn't create game servers; the Fleet does that.

## Where allocation fits in the lifecycle

1. The Fleet creates GameServers and their Pods.
2. A game server starts and calls `sdk.ready()`.
3. Agones marks that GameServer **Ready**. Ready means it is running and warm,
   but not reserved for anyone.
4. The backend calls the allocator. The allocator picks a Ready GameServer,
   marks it **Allocated**, and returns its address and ports.
5. The backend uses that address to mint the client's connect token through the
   [token service](token-mint.md). The client connects to the game server.
6. When the session ends, the game server calls `sdk.shutdown()`. Agones stops
   the Pod and the Fleet creates a replacement.

The allocator is not what makes a server Ready, and it does not start servers.
It only reserves one that is already Ready. Game clients don't call the
allocator directly; the backend does.

This is the same lifecycle described in [the root README](../../README.md#lifecycle).

## Allocator TLS

This is the weird one.

Agones creates the `agones-allocator` service and the Kubernetes Secret objects
it needs. These are real Secret resources in the cluster, not files baked into
an image.

| Kubernetes Secret | What it is | Created by |
|---|---|---|
| `allocator-tls` | allocator's server certificate and key | Agones, then replaced by cert-manager |
| `allocator-tls-ca` | CA clients use to verify the allocator's server certificate | Agones, updated by our setup script |
| `allocator-client.default` | backend's client certificate and key | Agones Helm chart |
| `allocator-client-ca` | list of client certificates the allocator accepts | Agones Helm chart |
| `kecleon-allocator-ca` | copy of the server CA in the backend's namespace | we create it |

Agones installs the allocator with a default self-signed server certificate. On
EKS the allocator is a LoadBalancer with a **hostname**, and that default cert is
not valid for the hostname. When the backend tries to connect, the TLS handshake
fails because it can't verify the allocator's certificate.

We fix that with cert-manager. The YAML doesn't define a CA directly; it defines:

- `cluster-issuer.yaml` — a `ClusterIssuer`, the thing that signs certificates
- `allocator-tls.yaml` — a `Certificate` request for a new allocator server
  certificate, with the LoadBalancer hostname and the in-cluster service DNS
  name in its SANs

cert-manager writes the new server certificate and key into the existing
`allocator-tls` Secret, replacing Agones's default certificate. The CA for that
certificate is then copied into `allocator-tls-ca`, which is the CA clients read
to trust the allocator.

> **CA vs certificate:** a CA signs certificates. With a self-signed issuer, the
> issued certificate is its own CA, so `ca.crt` is effectively the certificate.
> That's why the terms look interchangeable here, but in general they aren't.

The allocator uses mTLS, so the backend needs both sides:

- its client certificate/key from `allocator-client.default`
- the server CA

Kubernetes Secrets are namespaced. `allocator-tls-ca` lives in `agones-system`,
so the backend can't mount it from its own namespace. The backend needs a copy
as `kecleon-allocator-ca` in `default`.

Run the TLS setup after cert-manager and Agones are installed:

```sh
bash scripts/setup-allocator-tls.sh
```

That waits for the cert-manager webhook and the allocator LoadBalancer hostname,
applies the `ClusterIssuer` and `Certificate`, waits for the certificate to be
`Ready`, then copies the issued CA into `allocator-tls-ca`.

Then copy the CA into the backend's namespace:

```sh
kubectl get secret allocator-tls-ca -n agones-system \
  -o jsonpath='{.data.tls-ca\.crt}' | base64 -d > ca.crt

kubectl create secret generic kecleon-allocator-ca -n default \
  --from-file=tls-ca.crt=ca.crt \
  --dry-run=client -o yaml | kubectl apply -f -
```

The backend Deployment mounts the client cert and CA at `/certs/client` and
`/certs/ca`.
