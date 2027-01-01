# Kecleon infrastructure

Terraform is split into two roots because the Kubernetes and Helm providers must
connect to the EKS API during `plan`, after the cluster already exists.

## Layout

- `cluster/` — VPC and EKS cluster. Apply this first.
- `platform/` — Kubernetes and Helm providers plus the workload configuration
  (Agones, namespaces, charts, etc.). Apply this second.

`platform/` reads the cluster outputs from `cluster/terraform.tfstate`, so the
cluster must have been applied before planning anything in `platform/`.

## Apply order

```sh
cd terraform/cluster
terraform init
terraform apply

cd ../platform
terraform init
terraform apply
```

## Allocator TLS

Agones creates the `agones-allocator` service and Kubernetes Secret objects in
the cluster for its TLS material. The chart creates `allocator-client.default`
in the game-server namespace (`default` here):

| Kubernetes Secret | What it is | Created by |
|---|---|---|
| `allocator-tls` | allocator's server certificate and key | Agones, then replaced by cert-manager |
| `allocator-tls-ca` | CA clients use to verify the allocator's server certificate | Agones, updated by our setup script |
| `allocator-client.default` | backend's client certificate and key | Agones Helm chart |
| `allocator-client-ca` | list of client certificates the allocator accepts | Agones Helm chart |
| `kecleon-allocator-ca` | copy of the server CA in the backend's namespace | we create it |

On EKS the allocator is a LoadBalancer with a **hostname**, and the default
server certificate Agones generates is not valid for that hostname. We install
cert-manager and use it to issue a replacement server certificate.

The YAML files are:

- `cluster-issuer.yaml` — a `ClusterIssuer`, the thing that signs certificates
- `allocator-tls.yaml` — a `Certificate` request for the allocator's new server
  certificate, with the LoadBalancer hostname and the in-cluster service DNS
  name in its SANs

cert-manager writes the new server certificate/key into the existing
`allocator-tls` Secret, replacing Agones's default certificate. The generated CA
for that certificate is then copied into `allocator-tls-ca`, which is the CA
clients read to verify the allocator.

A CA and a certificate are not the same thing: a CA signs certificates. With a
self-signed issuer the certificate is its own CA (`ca.crt` is effectively the
certificate), which is why the terms look interchangeable here.

The backend uses mTLS, so it needs both sides:

- its client certificate/key from `allocator-client.default`
- the server CA

These are Kubernetes Secret objects stored in the cluster, not files baked into
the images. Kubernetes Secrets are namespaced, so the backend cannot mount
`allocator-tls-ca` from `agones-system`. It needs a copy in its own namespace as
`kecleon-allocator-ca`. Pods only see a Secret if they mount it, read it through
the Kubernetes API with RBAC, or receive a value from it through an env var.

Run the setup after cert-manager and Agones are installed:

```sh
bash scripts/setup-allocator-tls.sh
```

It waits for the cert-manager webhook and the allocator LoadBalancer hostname,
applies the `ClusterIssuer` and allocator `Certificate`, waits for the
certificate to be `Ready`, then copies the issued CA into `allocator-tls-ca`.

Then make the CA available to the backend in its namespace:

```sh
kubectl get secret allocator-tls-ca -n agones-system \
  -o jsonpath='{.data.tls-ca\.crt}' | base64 -d > ca.crt

kubectl create secret generic kecleon-allocator-ca -n default \
  --from-file=tls-ca.crt=ca.crt \
  --dry-run=client -o yaml | kubectl apply -f -
```

## Global Accelerator

The game-server Global Accelerator custom-routing resources live in
`cluster/global_accelerator.tf`. After applying `cluster/`, allow traffic to the
game-server subnets and publish the port mapping:

```sh
bash scripts/allow-global-accelerator-traffic.sh
bash scripts/sync-global-accelerator-mapping.sh
```

The mapping script creates the `kecleon-global-accelerator-mapping` ConfigMap
in `default` with:

- `mapping.json.gz` — `private-ip:host-port` → accelerator public port
- `accelerator-dns` — the accelerator DNS name
- `accelerator-arn` — the accelerator ARN

The mapping is static per subnet; it does not need refreshing when Fleets
autoscale. Refresh it if subnets or listener/destination port ranges change.
The backend still needs to mount/read this ConfigMap and use the mapped address
when minting connect tokens.

## State

Both roots currently use local state. Before this manages a real cluster, move
state to S3: create a bucket (for example `kecleon-terraform-state`) and enable
the commented `backend "s3"` block in both roots, using a different `key` per
root. Then run `terraform init -migrate-state` in each directory and update the
`terraform_remote_state` backend in `platform/main.tf` to match.

State files are ignored by git. Never commit them.
