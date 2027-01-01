terraform {
  required_version = ">= 1.5.7"

  required_providers {
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.0"
    }
  }

  # Mirror the cluster root's backend here once S3 remote state is enabled.
  # Use a different key, for example "platform/terraform.tfstate".
}

data "terraform_remote_state" "cluster" {
  backend = "local"

  config = {
    path = "${path.module}/../cluster/terraform.tfstate"
  }
}

locals {
  # Grabs the output from cluster/ and stores them as local vars
  cluster_name     = data.terraform_remote_state.cluster.outputs.cluster_name
  cluster_endpoint = data.terraform_remote_state.cluster.outputs.cluster_endpoint
  cluster_ca_data  = data.terraform_remote_state.cluster.outputs.cluster_certificate_authority_data

  eks_token_args = [
    "eks", "get-token",
    "--cluster-name", local.cluster_name,
    "--region", "eu-west-1",
  ]
}

# Providers are like the shit your adding to terraform itself
# Remember terraform can't just comminucate to all these services, you use providers to actually communicate to AWS and other API's
provider "kubernetes" {
  host                   = local.cluster_endpoint
  cluster_ca_certificate = base64decode(local.cluster_ca_data)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = local.eks_token_args
  }
}


provider "helm" {
  kubernetes = {
    host                   = local.cluster_endpoint
    cluster_ca_certificate = base64decode(local.cluster_ca_data)

    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = local.eks_token_args
    }
  }
}

# cert-manager issues the allocator's TLS certificate. It is installed once per
# cluster. The allocator Certificate itself is added after Agones gives its
# LoadBalancer a hostname.
resource "helm_release" "cert_manager" {
  name             = "cert-manager"
  repository       = "oci://quay.io/jetstack/charts"
  chart            = "cert-manager"
  version          = "v1.22.0"
  namespace        = "cert-manager"
  create_namespace = true
  wait             = true
  timeout          = 600

  set = [
    {
      name  = "crds.enabled"
      value = "true"
    }
  ]
}

# Keep this range aligned with the Global Accelerator destination port range.
# Global Accelerator custom routing reserves a mapping for every subnet IP
# multiplied by the destination ports, so a wide range can exceed its 65,535
# listener ports.
resource "helm_release" "agones" {
  name             = "agones"
  repository       = "https://agones.dev/chart/stable"
  chart            = "agones"
  version          = "1.63.0"
  namespace        = "agones-system"
  create_namespace = true
  wait             = true
  timeout          = 600

  set = [
    {
      name  = "gameservers.minPort"
      value = "7000"
    },
    {
      name  = "gameservers.maxPort"
      value = "7029"
    }
  ]
}
