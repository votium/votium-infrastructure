terraform {
  required_version = "~> 1.17"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  backend "s3" {
    bucket       = "votinum-tfstate-205080701190"
    key          = "prod/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region              = var.region
  allowed_account_ids = [var.account_id]

  default_tags {
    tags = {
      Project     = var.project
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}
data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  name            = "${var.project}-${var.environment}"
  azs             = slice(data.aws_availability_zones.available.names, 0, 3)
  fabric_nlb_name = "${local.name}-fabric"
}


# Modulo S3 para bucket de build (artifacts)
module "s3" {
  source = "../../modules/s3"

  name        = local.name
  kms_key_arn = module.security.kms_key_arn
}

# ------------------------------------------------------------------
# Módulo VPC
# ------------------------------------------------------------------
module "vpc" {
  source = "../../modules/vpc"

  name         = local.name
  cidr         = var.vpc_cidr
  azs          = local.azs
  cluster_name = var.cluster_name
}

#------------------------------------------------------------------
# Módulo Security
#------------------------------------------------------------------
module "security" {
  source = "../../modules/security"

  name   = local.name
  vpc_id = module.vpc.vpc_id
}

#------------------------------------------------------------------
# Módulo IAM
#------------------------------------------------------------------
module "iam" {
  source = "../../modules/iam"

  name                   = local.name
  cluster_name           = var.cluster_name
  kms_key_arn            = module.security.kms_key_arn
  artifacts_bucket_arn   = module.s3.bucket_arn
  api_config_secret_name = "votium/prod/api"
}

#------------------------------------------------------------------
# Módulo ECR
#------------------------------------------------------------------
module "ecr" {
  source = "../../modules/ecr"

  repositories         = var.ecr_repositories
  mutable_repositories = var.ecr_mutable_repositories
}

#------------------------------------------------------------------
# Módulo RDS
#------------------------------------------------------------------
module "rds" {
  count  = var.create_rds ? 1 : 0
  source = "../../modules/rds"

  name                  = local.name
  db_subnet_group_name  = module.vpc.database_subnet_group_name
  security_group_id     = module.security.rds_security_group_id
  kms_key_arn           = module.security.kms_key_arn
  engine_version        = var.rds_engine_version
  instance_class        = var.rds_instance_class
  allocated_storage     = var.rds_allocated_storage
  max_allocated_storage = var.rds_max_allocated_storage
  db_name               = var.rds_db_name
  username              = var.rds_username
}

#------------------------------------------------------------------
# Módulo EKS
#------------------------------------------------------------------
module "eks" {
  source = "../../modules/eks"

  cluster_name       = var.cluster_name
  kubernetes_version = var.kubernetes_version

  vpc_id             = module.vpc.vpc_id
  azs                = local.azs
  private_subnet_ids = module.vpc.private_subnet_ids

  cluster_role_arn       = module.iam.cluster_role_arn
  node_role_arn          = module.iam.node_role_arn
  bastion_role_arn       = module.iam.bastion_role_arn
  ebs_csi_role_arn       = module.iam.ebs_csi_role_arn
  lb_controller_role_arn = module.iam.lb_controller_role_arn

  kms_key_arn               = module.security.kms_key_arn
  app_security_group_id     = module.security.app_security_group_id
  bastion_security_group_id = module.security.bastion_security_group_id

  public_access_cidrs = var.eks_public_access_cidrs

  node_instance_types = var.node_instance_types
  node_ami_type       = var.node_ami_type
  node_min_size       = var.node_min_size
  node_desired_size   = var.node_desired_size
  node_max_size       = var.node_max_size
  node_disk_size      = var.node_disk_size

  graviton_min_size     = var.graviton_min_size
  graviton_desired_size = var.graviton_desired_size
  graviton_max_size     = var.graviton_max_size
  graviton_disk_size    = var.graviton_disk_size

  log_retention_days        = var.eks_log_retention_days
  backend_role_arn          = module.iam.backend_role_arn
  external_secrets_role_arn = module.iam.external_secrets_role_arn
}


# ------------------------------------------------------------------
# Módulo GitHub OIDC
# ------------------------------------------------------------------
module "github_oidc" {
  source = "../../modules/github-oidc"

  name                = local.name
  ecr_repository_arns = module.ecr.repository_arns
  roles               = var.github_ecr_roles
}

#------------------------------------------------------------------
# Módulo Bastion
#------------------------------------------------------------------
module "bastion" {
  source     = "../../modules/bastion"
  depends_on = [module.vpc]

  name                  = local.name
  cluster_name          = var.cluster_name
  kubernetes_version    = var.kubernetes_version
  region                = var.region
  subnet_id             = module.vpc.private_subnet_ids[0]
  security_group_id     = module.security.bastion_security_group_id
  instance_profile_name = module.iam.bastion_instance_profile_name
  instance_type         = var.bastion_instance_type
  kms_key_arn           = module.security.kms_key_arn
  artifacts_bucket      = module.s3.bucket_name
  root_volume_size      = 50
}

#------------------------------------------------------------------
# Módulo DNS
#------------------------------------------------------------------
module "dns" {
  source = "../../modules/dns"

  fabric_domain = var.fabric_domain
  vpc_id        = module.vpc.vpc_id
  nlb_name      = var.fabric_nlb_created ? local.fabric_nlb_name : null
}

# Configuración que el bastión descarga con `sync-cluster-env`
resource "aws_s3_object" "cluster_env" {
  bucket       = module.s3.bucket_name
  key          = "infra/cluster.env"
  content_type = "text/plain"

  content = <<-EOT
    AWS_REGION=${var.region}
    AWS_ACCOUNT_ID=${var.account_id}
    CLUSTER_NAME=${var.cluster_name}
    KUBERNETES_VERSION=${var.kubernetes_version}
    VPC_ID=${module.vpc.vpc_id}
    KMS_KEY_ARN=${module.security.kms_key_arn}
    NLB_NAME=${local.fabric_nlb_name}
    NLB_SECURITY_GROUP_ID=${module.security.nlb_security_group_id}
    FABRIC_DOMAIN=${var.fabric_domain}
    ARTIFACTS_BUCKET=${module.s3.bucket_name}
    ECR_REGISTRY=${var.account_id}.dkr.ecr.${var.region}.amazonaws.com
  EOT
}

#------------------------------------------------------------------
# Módulo Public Edge (ALB y certificados)
#------------------------------------------------------------------
module "public_edge" {
  source   = "../../modules/public_edge"
  alb_name = "votium-prod-public"
}
