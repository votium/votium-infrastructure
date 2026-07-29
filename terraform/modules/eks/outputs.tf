output "cluster_endpoint" {
  description = "Endpoint de la API de Kubernetes"
  value       = aws_eks_cluster.this.endpoint
}

output "cluster_name" {
  description = "Nombre del cluster EKS"
  value       = aws_eks_cluster.this.name
}

output "cluster_arn" {
  description = "ARN del cluster EKS"
  value       = aws_eks_cluster.this.arn
}

output "cluster_certificate_authority_data" {
  description = "Certificado CA del cluster en base64"
  value       = aws_eks_cluster.this.certificate_authority[0].data
}

output "cluster_version" {
  description = "Version de Kubernetes del cluster"
  value       = aws_eks_cluster.this.version
}

output "cluster_security_group_id" {
  description = "ID del Security Group asociado al plano de control"
  value       = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
}

output "oidc_provider_arn" {
  description = "ARN del proveedor OIDC para IRSA"
  value       = aws_iam_openid_connect_provider.this.arn
}

output "oidc_provider_url" {
  description = "URL del proveedor OIDC"
  value       = aws_iam_openid_connect_provider.this.url
}

output "node_role_arn" {
  description = "ARN del IAM Role asignado a los nodos workers"
  value       = aws_iam_role.node.arn
}

output "node_role_name" {
  description = "Nombre del IAM Role asignado a los nodos workers"
  value       = aws_iam_role.node.name
}

output "cluster_role_arn" {
  description = "ARN del IAM Role del plano de control"
  value       = aws_iam_role.cluster.arn
}