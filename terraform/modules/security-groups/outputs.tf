output "alb_security_group_id" {
  description = "ID del Security Group del ALB"
  value       = aws_security_group.alb.id
}

output "eks_cluster_security_group_id" {
  description = "ID del Security Group del plano de control EKS"
  value       = aws_security_group.eks_cluster.id
}

output "eks_nodes_security_group_id" {
  description = "ID del Security Group de nodos EKS"
  value       = aws_security_group.eks_nodes.id
}

output "bastion_security_group_id" {
  description = "ID del Security Group del bastion host"
  value       = try(one(aws_security_group.bastion[*].id), null)
}

output "internal_security_group_id" {
  description = "ID del Security Group de comunicación interna"
  value       = aws_security_group.internal.id
}

output "rds_security_group_id" {
  description = "ID del Security Group de RDS"
  value       = aws_security_group.rds.id
}
