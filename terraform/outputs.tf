# ---------------------------------------------------------------------------
# Networking outputs
# ---------------------------------------------------------------------------
output "vpc_id" {
  description = "ID de la VPC"
  value       = module.networking.vpc_id
}

output "vpc_cidr" {
  description = "CIDR de la VPC"
  value       = module.networking.vpc_cidr
}

output "public_subnet_ids" {
  description = "Lista de IDs de subnets públicas"
  value       = module.networking.public_subnet_ids
}

output "private_subnet_ids" {
  description = "Lista de IDs de subnets privadas"
  value       = module.networking.private_subnet_ids
}

output "public_subnet_cidrs" {
  description = "Lista de CIDR de subnets públicas"
  value       = module.networking.public_subnet_cidrs
}

output "private_subnet_cidrs" {
  description = "Lista de CIDR de subnets privadas"
  value       = module.networking.private_subnet_cidrs
}

output "availability_zones" {
  description = "Zonas de disponibilidad utilizadas"
  value       = module.networking.availability_zones
}

# ---------------------------------------------------------------------------
# Security Group outputs
# ---------------------------------------------------------------------------
output "alb_security_group_id" {
  description = "ID del Security Group del ALB"
  value       = module.security_groups.alb_security_group_id
}

output "eks_cluster_security_group_id" {
  description = "ID del Security Group del plano de control EKS"
  value       = module.security_groups.eks_cluster_security_group_id
}

output "eks_nodes_security_group_id" {
  description = "ID del Security Group de nodos EKS"
  value       = module.security_groups.eks_nodes_security_group_id
}

output "bastion_security_group_id" {
  description = "ID del Security Group del bastion host (vacío si no configurado)"
  value       = try(module.security_groups.bastion_security_group_id, null)
}

output "internal_security_group_id" {
  description = "ID del Security Group de comunicación interna"
  value       = module.security_groups.internal_security_group_id
}

output "rds_security_group_id" {
  description = "ID del Security Group de RDS"
  value       = module.security_groups.rds_security_group_id
}

# ---------------------------------------------------------------------------
# ECR outputs
# ---------------------------------------------------------------------------
output "ecr_repository_urls" {
  description = "URLs completas de los repositorios ECR por componente"
  value       = module.ecr.repository_urls
}

output "ecr_repository_arns" {
  description = "ARNs de los repositorios ECR por componente"
  value       = module.ecr.repository_arns
}

# ---------------------------------------------------------------------------
# EKS outputs TODO: Uncomment when EKS module is enabled
# ---------------------------------------------------------------------------
# output "eks_cluster_endpoint" {
#   description = "Endpoint de la API de Kubernetes"
#   value       = module.eks.cluster_endpoint
# }

# output "eks_cluster_name" {
#   description = "Nombre del clúster EKS"
#   value       = module.eks.cluster_name
# }

# output "eks_cluster_arn" {
#   description = "ARN del clúster EKS"
#   value       = module.eks.cluster_arn
# }

# output "eks_cluster_certificate_authority_data" {
#   description = "Certificado CA del clúster en base64"
#   value       = module.eks.cluster_certificate_authority_data
# }

# output "eks_cluster_version" {
#   description = "Versión de Kubernetes del clúster"
#   value       = module.eks.cluster_version
# }

# output "eks_oidc_provider_arn" {
#   description = "ARN del proveedor OIDC para IRSA"
#   value       = module.eks.oidc_provider_arn
# }

# output "eks_oidc_provider_url" {
#   description = "URL del proveedor OIDC"
#   value       = module.eks.oidc_provider_url
# }

# output "eks_node_role_arn" {
#   description = "ARN del IAM Role asignado a los nodos workers"
#   value       = module.eks.node_role_arn
# }

# ---------------------------------------------------------------------------
# GitHub Actions IAM outputs
# ---------------------------------------------------------------------------
output "github_oidc_provider_arn" {
  description = "ARN del OIDC Provider de GitHub Actions"
  value       = module.github_actions_iam.oidc_provider_arn
}

output "github_actions_role_arns" {
  description = "ARNs de los IAM Roles para GitHub Actions por repositorio"
  value       = module.github_actions_iam.role_arns
}

output "github_actions_role_names" {
  description = "Nombres de los IAM Roles para GitHub Actions por repositorio"
  value       = module.github_actions_iam.role_names
}
