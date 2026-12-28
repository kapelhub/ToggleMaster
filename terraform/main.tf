provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "ToggleMaster"
      Environment = var.environment
      ManagedBy   = "Terraform"
    }
  }
}

module "network" {
  source = "./modules/network"

  name     = "togglemaster-${var.environment}"
  vpc_cidr = var.vpc_cidr
  subnets  = var.subnets
}

module "eks" {
  source = "./modules/eks"

  name                    = "togglemaster-${var.environment}"
  cluster_role_arn        = var.eks_cluster_role_arn
  node_role_arn           = var.eks_node_role_arn
  public_access_cidrs     = var.eks_public_access_cidrs
  allow_lab_pod_node_role = var.allow_lab_pod_node_role
  subnet_ids              = values(module.network.private_subnet_ids)
}

module "data" {
  source = "./modules/data"

  name                     = "togglemaster-${var.environment}"
  vpc_id                   = module.network.vpc_id
  private_subnet_ids       = values(module.network.private_subnet_ids)
  client_security_group_id = module.eks.cluster_security_group_id
}

module "services" {
  source = "./modules/services"

  name = "togglemaster-${var.environment}"
}
