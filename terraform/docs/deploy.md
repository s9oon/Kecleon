# Deploy Kecleon

Short version: apply Terraform, create the cluster Secrets, build/push the three
images, apply the Kubernetes manifests, then point the game client at the API
Gateway URL.

Run these from the repository root. You need AWS credentials, Terraform,
`kubectl`, Docker, and Bash. For generating the secrets you also need Python.

## 1. Create the cluster

```sh
terraform -chdir=terraform/cluster init
terraform -chdir=terraform/cluster apply
```

This creates the VPC, EKS, Global Accelerator, and the public `/join` API
(API Gateway + NLB).

Point `kubectl` at the new cluster:

```sh
CLUSTER_NAME=$(terraform -chdir=terraform/cluster output -raw cluster_name)
aws eks update-kubeconfig --region eu-west-1 --name "$CLUSTER_NAME"
```

## 2. Install the platform

```sh
terraform -chdir=terraform/platform init
terraform -chdir=terraform/platform apply
```

This installs cert-manager and Agones.

## 3. Create the Secrets

Skip this step if the Secrets already exist and use the right keys.

`kecleon-netcode` is shared by the game server and token-mint. The private key
has to be 32 comma-separated bytes:

```sh
NETCODE_KEY=$(python -c "import os; print(','.join(map(str, os.urandom(32))))")
MINT_SECRET=$(python -c "import secrets; print(secrets.token_hex(32))")

kubectl create secret generic kecleon-netcode -n default \
  --from-literal=private-key="$NETCODE_KEY" \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl create secret generic kecleon-mint -n default \
  --from-literal=secret="$MINT_SECRET" \
  --dry-run=client -o yaml | kubectl apply -f -
```

The game server uses `kecleon-netcode` too, so if you already have one, keep
that value.

## 4. Fix up the allocator TLS

```sh
bash scripts/setup-allocator-tls.sh
```

Then copy the allocator CA into the backend namespace:

```sh
kubectl get secret allocator-tls-ca -n agones-system \
  -o jsonpath='{.data.tls-ca\.crt}' | base64 -d > ca.crt

kubectl create secret generic kecleon-allocator-ca -n default \
  --from-file=tls-ca.crt=ca.crt \
  --dry-run=client -o yaml | kubectl apply -f -
```

`allocator-client.default` is created by Agones; don't create it manually.

## 5. Build and push the images

There are three images:

| Image | Build context | Dockerfile |
|---|---|---|
| token-mint | `crates/` | `crates/Dockerfile` |
| control plane | `controlplane/` | `controlplane/Dockerfile` |
| game server | `game/` | `game/Dockerfile` |

Pick a registry and tag, build, and push them:

```sh
docker build -f crates/Dockerfile -t <registry>/kecleon-token-mint:<tag> crates
docker build -f controlplane/Dockerfile -t <registry>/kecleon-backend:<tag> controlplane
docker build -f game/Dockerfile -t <registry>/kecleon-gameserver:<tag> game

docker push <registry>/kecleon-token-mint:<tag>
docker push <registry>/kecleon-backend:<tag>
docker push <registry>/kecleon-gameserver:<tag>
```

Put them wherever your cluster can pull them from, then set the image references
in the blank fields:

- `terraform/platform/token-mint.yaml`
- `terraform/platform/backend.yaml`
- `terraform/platform/fleet.yaml`

## 6. Publish the game-server mapping

Global Accelerator needs to be allowed to reach the game-server subnets, and the
backend needs the port mapping ConfigMap:

```sh
bash scripts/allow-global-accelerator-traffic.sh
bash scripts/sync-global-accelerator-mapping.sh
```

The mapping ConfigMap has to exist **before** the backend starts.

## 7. Deploy the workload manifests

```sh
kubectl apply -f terraform/platform/token-mint.yaml
kubectl apply -f terraform/platform/backend.yaml
kubectl apply -f terraform/platform/fleet.yaml
```

Wait for the pods:

```sh
kubectl -n default rollout status deployment/token-mint
kubectl -n default rollout status deployment/backend
kubectl -n default get pods
```

And wait for at least one game server to be Ready:

```sh
kubectl -n default get gameservers
```

## 8. Get the public API URL

```sh
API_URL=$(terraform -chdir=terraform/cluster output -raw api_gateway_url)
echo "$API_URL"
```

The game client appends `/join` to that URL. Test it:

```sh
curl -sS -X POST "$API_URL/join"
```

You should get JSON with `address`, `port`, `gameServerName`, and `token`.

Run the game client:

```sh
cd game
KECLEON_BACKEND_URL="$API_URL" cargo run --features client --bin client
```

## Update

### Terraform changes

```sh
terraform -chdir=terraform/cluster apply
terraform -chdir=terraform/platform apply
```

If the cluster output changed, apply `platform/` again after `cluster/`.

### Image changes

Build and push with a new tag, update the image field in the relevant manifest,
then:

```sh
kubectl apply -f terraform/platform/<manifest>.yaml
kubectl -n default rollout status deployment/<name>
```

Use a new tag. The manifests use `imagePullPolicy: IfNotPresent`, so reusing the
same tag won't make existing nodes pull the new image.

### Secret or mapping changes

Recreate the Secret/ConfigMap, then restart the pods that read it:

```sh
kubectl -n default rollout restart deployment/token-mint deployment/backend
```

If the game-server subnets or port range changed, update the cluster Terraform
first, then re-run the two GA scripts and restart the backend.

## Destroy

Delete the Kubernetes resources first, then destroy the Terraform roots in this
order:

```sh
kubectl delete -f terraform/platform/fleet.yaml --ignore-not-found
kubectl delete -f terraform/platform/backend.yaml --ignore-not-found
kubectl delete -f terraform/platform/token-mint.yaml --ignore-not-found

terraform -chdir=terraform/platform destroy
terraform -chdir=terraform/cluster destroy
```

This removes the EKS cluster, VPC, Global Accelerator, API Gateway, and NLB. The
images in your registry and any Terraform state buckets are not deleted.

## If something is broken

- **Backend Pod won't start:** the mapping ConfigMap or one of the Secrets is
  missing.
- **token-mint crashes:** `kecleon-netcode` is missing, or `private-key` is not
  exactly 32 comma-separated bytes.
- **API Gateway returns 502/503:** check the backend Pod, the NLB target group
  health, and that the backend Service is `NodePort` 30080.
- **Allocator TLS fails:** `allocator-tls` isn't Ready or the allocator
  LoadBalancer hostname is still pending.
- **Game client gets a token but can't connect:** check the game servers are
  Ready, the mapping ConfigMap is from the current subnets/ports, and the game
  server image is set in `fleet.yaml`.
