# Kecleon infrastructure

Terraform is split into two roots because the Kubernetes and Helm providers must
connect to the EKS API during `plan`, after the cluster already exists.

## Layout

- `cluster/` — VPC and EKS cluster. Apply this first.
- `platform/` — cert-manager, Agones, the Kubernetes/Helm providers, and the
  workload configuration.

`platform/` reads the cluster outputs from `cluster/terraform.tfstate`, so the
cluster has to exist before you plan anything in `platform/`.

## Apply order

```sh
cd terraform/cluster
terraform init
terraform apply

cd ../platform
terraform init
terraform apply
```

The platform apply installs cert-manager and Agones. The allocator TLS step below
comes after that.

## Allocator TLS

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

This is the weird one.

Agones installs the allocator with a default self-signed server certificate. On
EKS the allocator is a LoadBalancer with a **hostname**, and that default cert is
not valid for the hostname. When the Go backend tries to connect, the TLS
handshake fails because it can't verify the allocator's certificate.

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

## Global Accelerator

Game-server nodes stay private. Global Accelerator custom routing gives players
a public front door that maps into those private nodes.

The resources live in `cluster/global_accelerator.tf`: one custom-routing
accelerator per cluster/region, a listener, and an endpoint group for the
game-server subnets. The destination port range matches Agones: `7000–7029`.

After applying `cluster/`:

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
