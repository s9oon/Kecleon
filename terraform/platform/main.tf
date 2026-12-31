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
