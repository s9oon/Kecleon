# Token mint

[`crates/lightyear_auth`](../../crates/lightyear_auth) is the crate that mints
Lightyear netcode connect tokens. [`crates/token-mint`](../../crates/token-mint) is a
small Axum service that wraps it.

The Go control plane calls the service; the game client never does.

## Runtime contract

```text
POST http://token-mint:8080/internal/mint
Authorization: Bearer <KECLEON_MINT_SECRET>

{ "server_addr": "host:port", "client_id": 123456789 }

→ { "token": "<base64 netcode connect token>" }
```

The service resolves `server_addr` to an IP before minting, because the netcode
token stores IP addresses, not hostnames. It uses the first resolved address.

## Kubernetes Secret requirements

In the `default` namespace:

- `kecleon-netcode` with key `private-key` — 32 comma-separated bytes. The game
  server uses the same secret.
- `kecleon-mint` with key `secret` — the bearer secret shared with the Go control
  plane.

## Build and deploy

```sh
docker build -f crates/Dockerfile -t registry/kecleon-token-mint:latest crates
docker push registry/kecleon-token-mint:latest
kubectl apply -f terraform/platform/token-mint.yaml
```

Set the `token-mint` image in
[`platform/token-mint.yaml`](../platform/token-mint.yaml) before applying.

The Go control plane calls `KECLEON_MINT_URL=http://token-mint:8080/internal/mint`.
It passes `acceleratorDNS:publicPort`, resolved from the Global Accelerator
mapping ConfigMap. The token-minter resolves that hostname to an IP before
putting it in the token.
