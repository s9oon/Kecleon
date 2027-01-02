# Kecleon infrastructure

Terraform is split into two roots because the Kubernetes and Helm providers must
connect to the EKS API during `plan`, after the cluster already exists.

For step-by-step deploy, update, and destroy commands, see
[deploy.md](docs/deploy.md).

## Layout

- `cluster/` — VPC, EKS cluster, game-server Global Accelerator, and the public
  API Gateway/NLB for the backend. Apply this first.
- `platform/` — Kubernetes and Helm providers, cert-manager, Agones, and the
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

The platform apply installs cert-manager and Agones.

## How the pieces fit

Players call the public API Gateway `/join` endpoint, which forwards to the Go
backend. A Fleet creates GameServers and their Pods. A game server calls
`sdk.ready()`, which marks it **Ready**. The backend then calls the Agones
allocator, which reserves a Ready server and returns its private address and
ports. It maps that through Global Accelerator and calls the Rust token service
to mint the connect token. See [the game-server lifecycle](../README.md#lifecycle).

## Docs

- [Deploy, update, destroy](docs/deploy.md) — the full command sequence.
- [Allocator](docs/allocator.md) — how Ready servers are allocated, and the
  allocator's TLS and Kubernetes Secrets.
- [Global Accelerator](docs/global-accelerator.md) — how private game-server
  nodes get a public entry point, and how to publish the port mapping.
- [Token mint](docs/token-mint.md) — the Rust netcode token service the control
  plane calls.
- [Terraform state](docs/state.md) — local state now, S3 state later.
