data "aws_region" "current" {}

locals {
  # /24 públicas: 10.0.0.0/24, 10.0.1.0/24, 10.0.2.0/24
  public_subnets = [for i in range(length(var.azs)) : cidrsubnet(var.cidr, 8, i)]

  # /24 datos: 10.0.8.0/24, 10.0.9.0/24, 10.0.10.0/24
  database_subnets = [for i in range(length(var.azs)) : cidrsubnet(var.cidr, 8, i + 8)]

  # /20 aplicación: 10.0.16.0/20, 10.0.32.0/20, 10.0.48.0/20
  private_subnets = [for i in range(length(var.azs)) : cidrsubnet(var.cidr, 4, i + 1)]

  cluster_tag = {
    "kubernetes.io/cluster/${var.cluster_name}" = "shared"
  }
}

module "this" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = var.name
  cidr = var.cidr
  azs  = var.azs

  public_subnets   = local.public_subnets
  private_subnets  = local.private_subnets
  database_subnets = local.database_subnets

  public_subnet_names   = [for az in var.azs : "${var.name}-public-${az}"]
  private_subnet_names  = [for az in var.azs : "${var.name}-app-${az}"]
  database_subnet_names = [for az in var.azs : "${var.name}-data-${az}"]

  enable_dns_support   = true
  enable_dns_hostnames = true

  # Un NAT Gateway por AZ
  enable_nat_gateway     = true
  single_nat_gateway     = false
  one_nat_gateway_per_az = true

  # Subnets de datos: tabla de rutas propia, SIN ruta a IGW ni NAT
  create_database_subnet_group           = true
  create_database_subnet_route_table     = true
  create_database_internet_gateway_route = false
  create_database_nat_gateway_route      = false

  public_subnet_tags = merge(local.cluster_tag, {
    "kubernetes.io/role/elb" = "1"
  })

  private_subnet_tags = merge(local.cluster_tag, {
    "kubernetes.io/role/internal-elb" = "1"
  })

  database_subnet_tags = {
    Tier = "data"
  }
}

# Endpoint gateway de S3 (gratis): el tráfico a S3 y a las capas de ECR
# no pasa por los NAT
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = module.this.vpc_id
  service_name      = "com.amazonaws.${data.aws_region.current.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = module.this.private_route_table_ids

  tags = {
    Name = "${var.name}-s3"
  }
}
