terraform {
  required_version = ">= 1.5.7"

  required_providers {
    # AWS provider uses the AWS SDK credential chain by default.
    # You can use assume roles with IAM if you are a beta working on the servers.
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }

  # State is local for now. When the state bucket exists, enable S3 remote
  # state here and configure the same backend in ../platform/main.tf
  # (only the key should differ).
  #
  # backend "s3" {
  #   bucket       = "kecleon-terraform-state"
  #   key          = "cluster/terraform.tfstate"
  #   region       = "eu-west-1"
  #   encrypt      = true
  #   use_lockfile = true
  # }
}

provider "aws" {
  region = "eu-west-1" # Just the region
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = "my-vpc"
  cidr = "10.0.0.0/16"                # Defines IP range ( you'll notice subnets live in the paramaters of this )
  azs  = ["eu-west-1a", "eu-west-1b"] # Availability Zones within the eu-west-1 region

  private_subnets = ["10.0.1.0/24", "10.0.2.0/24"]
  public_subnets  = ["10.0.101.0/24", "10.0.102.0/24"]

  enable_nat_gateway = true # required if private network needs outbound internet access
  single_nat_gateway = true
}

# EKS is AWS's Elastic Kubernetes Service, it's really good so use it fam
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.31"

  name               = "my-cluster"
  kubernetes_version = "1.37"

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  enable_cluster_creator_admin_permissions = true

  addons = {
    coredns    = {}
    kube-proxy = {}
    vpc-cni = {
      before_compute = true
    }
  }

  node_security_group_additional_rules = {
    gameservers_udp = {
      description = "Game server UDP traffic"
      protocol    = "udp"
      from_port   = 7000
      to_port     = 7029
      type        = "ingress"
      cidr_blocks = ["0.0.0.0/0"]
    }
    gameservers_tcp = {
      description = "Game server TCP traffic"
      protocol    = "tcp"
      from_port   = 7000
      to_port     = 7029
      type        = "ingress"
      cidr_blocks = ["0.0.0.0/0"]
    }
    backend_api = {
      description = "Backend API NodePort for the API Gateway NLB"
      protocol    = "tcp"
      from_port   = 30080
      to_port     = 30080
      type        = "ingress"
      cidr_blocks = concat([module.vpc.vpc_cidr_block], data.aws_ip_ranges.api_gateway.cidr_blocks)
    }
  }

  eks_managed_node_groups = { # Defines the EC2 worker nodes managed by EKS
    default = {
      min_size       = 1
      max_size       = 3
      desired_size   = 2
      instance_types = ["t3.medium"] # The actual hardware spec
    }
  }
}
