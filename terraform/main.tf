module "networking" {
  source = "./modules/networking"

  vpc_cidr                 = var.vpc_cidr
  availability_zones       = var.availability_zones
  public_subnet_cidrs      = var.public_subnet_cidrs
  private_subnet_cidrs     = var.private_subnet_cidrs
  enable_vpn_gateway       = var.enable_vpn_gateway
  enable_nat_gateway       = var.enable_nat_gateway
  nat_gateway_per_az       = var.nat_gateway_per_az
  enable_flow_logs         = var.enable_flow_logs
  flow_logs_retention_days = var.flow_logs_retention_days
  name_prefix              = local.name_prefix
  common_tags              = local.common_tags
}

module "security_groups" {
  source = "./modules/security-groups"

  vpc_id               = module.networking.vpc_id
  vpc_cidr             = module.networking.vpc_cidr
  private_subnet_cidrs = module.networking.private_subnet_cidrs
  allowed_ssh_cidrs    = var.allowed_ssh_cidrs
  name_prefix          = local.name_prefix
  common_tags          = local.common_tags
}

module "ecr" {
  source = "./modules/ecr"

  name_prefix          = local.name_prefix
  common_tags          = local.common_tags
  repositories         = var.ecr_repositories
  image_tag_mutability = "IMMUTABLE"
  scan_on_push         = true
  encryption_type      = "AES256"
  force_delete         = var.ecr_force_delete
  retention_count      = var.ecr_image_retention_count
}

module "eks" {
  source = "./modules/eks"

  name_prefix               = local.name_prefix
  common_tags               = local.common_tags
  vpc_id                    = module.networking.vpc_id
  private_subnet_ids        = module.networking.private_subnet_ids
  cluster_security_group_id = module.security_groups.eks_cluster_security_group_id
  node_security_group_id    = module.security_groups.eks_nodes_security_group_id
  cluster_version           = var.eks_cluster_version
  node_instance_types       = var.eks_node_instance_types
  node_desired_size         = var.eks_node_desired_size
  node_min_size             = var.eks_node_min_size
  node_max_size             = var.eks_node_max_size
  endpoint_public_access    = var.eks_endpoint_public_access
  endpoint_private_access   = var.eks_endpoint_private_access
  public_access_cidrs       = var.eks_public_access_cidrs
  cluster_name              = var.eks_cluster_name
}

module "github_actions_iam" {
  source = "./modules/github-actions-iam"

  name_prefix                 = local.name_prefix
  common_tags                 = local.common_tags
  github_actions_repositories = var.github_actions_repositories
}
