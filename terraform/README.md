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

Install cert-manager and Agones first. From the repo root, once the allocator
Service has its LoadBalancer hostname:

```sh
export ALLOCATOR_HOSTNAME=$(kubectl get svc agones-allocator -n agones-system \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')

kubectl apply -f terraform/platform/cluster-issuer.yaml
envsubst '${ALLOCATOR_HOSTNAME}' < terraform/platform/allocator-tls.yaml | kubectl apply -f -

kubectl wait certificate/allocator-tls -n agones-system \
  --for=condition=Ready --timeout=300s

bash scripts/configure-agones-tls.sh
```

That waits for the cert-manager webhook and the allocator LoadBalancer
hostname, applies the `ClusterIssuer` and allocator `Certificate`, then copies
the issued CA into the `allocator-tls-ca` Secret. It does not distribute the
CA or client certificate to the backend.

## State

Both roots currently use local state. Before this manages a real cluster, move
state to S3: create a bucket (for example `kecleon-terraform-state`) and enable
the commented `backend "s3"` block in both roots, using a different `key` per
root. Then run `terraform init -migrate-state` in each directory and update the
`terraform_remote_state` backend in `platform/main.tf` to match.

State files are ignored by git. Never commit them.
