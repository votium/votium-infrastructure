module "networking" {
  source = "./modules/networking"

  vpc_cidr                 = var.vpc_cidr
  availability_zones       = var.availability_zones
  public_subnet_cidrs      = var.public_subnet_cidrs
  private_subnet_cidrs     = var.private_subnet_cidrs
  enable_vpn_gateway       = var.enable_vpn_gateway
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
