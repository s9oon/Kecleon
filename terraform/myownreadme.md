# Kecleon infrastructure

Terraform is split into two roots because the Kubernetes and Helm providers must
connect to the EKS API during `plan`, after the cluster already exists.

## Layout

- `cluster/` — VPC and EKS cluster. Apply this first.
- `platform/` — Kubernetes and Helm providers plus the workload configuration
  (Agones, namespaces, charts, etc.). Apply this second.

`platform/` reads the cluster outputs from `cluster/terraform.tfstate`, so the
cluster must have been applied before planning anything in `platform/`.

First step, is applying the cluster/ terraform
Then apploy the platform/ terraform

Then we have a weird one, basically when you install cert manager, you get a default CA
However this default CA isn't trusted by the agones allocator (a entity in the cluster)
So we use a yaml to define the new CA, and then swpa the default cert manager with the new one
After that we need our go backend to trust the CA, so we take the generated CA and put it into the clusters secrets (allocator-tls-ca)
