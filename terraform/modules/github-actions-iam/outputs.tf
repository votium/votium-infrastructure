output "oidc_provider_arn" {
  description = "ARN del OIDC Provider de GitHub Actions"
  value       = aws_iam_openid_connect_provider.github.arn
}

output "role_arns" {
  description = "ARNs de los IAM Roles por repositorio"
  value = {
    for k, role in aws_iam_role.github_actions :
    k => role.arn
  }
}

output "role_names" {
  description = "Nombres de los IAM Roles por repositorio"
  value = {
    for k, role in aws_iam_role.github_actions :
    k => role.name
  }
}
