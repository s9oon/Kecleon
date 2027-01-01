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

Install cert-manager and Agones first. From the repo root:

```sh
bash scripts/setup-allocator-tls.sh
```

That waits for the cert-manager webhook and the allocator LoadBalancer hostname,
applies the `ClusterIssuer` and allocator `Certificate`, waits for the
certificate to be `Ready`, then runs `scripts/configure-agones-tls.sh` to copy
the issued CA into `allocator-tls-ca`. It does not distribute the CA or client
certificate to the backend.

This is the script to call later if you want Terraform to run it automatically
with a `local-exec` provisioner.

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
