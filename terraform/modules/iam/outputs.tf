output "cluster_role_arn" {
  value = aws_iam_role.cluster.arn
}

output "node_role_arn" {
  value = aws_iam_role.node.arn
}

output "bastion_role_arn" {
  value = aws_iam_role.bastion.arn
}

output "bastion_instance_profile_name" {
  value = aws_iam_instance_profile.bastion.name
}

output "ebs_csi_role_arn" {
  value = module.ebs_csi_pod_identity.iam_role_arn
}

output "lb_controller_role_arn" {
  value = module.lb_controller_pod_identity.iam_role_arn
}

output "backend_role_arn" {
  description = "IAM Role del backend para gestionar llaves de firma"
  value       = module.backend_pod_identity.iam_role_arn
}

output "external_secrets_role_arn" {
  description = "IAM Role de External Secrets Operator"
  value       = module.external_secrets_pod_identity.iam_role_arn
}
