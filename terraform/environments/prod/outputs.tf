output "account_id" {
  value = data.aws_caller_identity.current.account_id
}

output "azs" {
  value = local.azs
}

output "vpc_id" {
  value = module.vpc.vpc_id
}

output "private_subnet_ids" {
  value = module.vpc.private_subnet_ids
}

output "database_subnet_ids" {
  value = module.vpc.database_subnet_ids
}

output "nat_public_ips" {
  value = module.vpc.nat_public_ips
}

output "kms_key_arn" {
  value = module.security.kms_key_arn
}

output "nlb_security_group_id" {
  description = "Va en la anotacion aws-load-balancer-security-groups del Service de Traefik"
  value       = module.security.nlb_security_group_id
}

output "app_security_group_id" {
  value = module.security.app_security_group_id
}

output "bastion_role_arn" {
  value = module.iam.bastion_role_arn
}

output "ebs_csi_role_arn" {
  value = module.iam.ebs_csi_role_arn
}

output "lb_controller_role_arn" {
  value = module.iam.lb_controller_role_arn
}

output "ecr_repository_urls" {
  value = module.ecr.repository_urls
}

output "ecr_repository_arns" {
  value = module.ecr.repository_arns
}

output "rds_endpoint" {
  value = try(module.rds[0].endpoint, null)
}

output "rds_master_user_secret_arn" {
  value = try(module.rds[0].master_user_secret_arn, null)
}

output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "cluster_security_group_id" {
  value = module.eks.cluster_security_group_id
}

output "github_role_arns" {
  description = "ARNs para role-to-assume en los workflows de GitHub Actions"
  value       = module.github_oidc.role_arns
}

output "bastion_instance_id" {
  value = module.bastion.instance_id
}

output "bastion_ssm_command" {
  value = "aws ssm start-session --target ${module.bastion.instance_id} --region ${var.region}"
}

output "fabric_zone_id" {
  value = module.dns.fabric_zone_id
}

output "artifacts_bucket" {
  value = module.s3.bucket_name
}

output "public_certificate_arn" {
  value = module.public_edge.certificate_arn
}
