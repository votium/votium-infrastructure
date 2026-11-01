output "provider_arn" {
  value = aws_iam_openid_connect_provider.github.arn
}

output "role_arns" {
  description = "Mapa clave => ARN del rol (va en role-to-assume del workflow)"
  value       = { for k, r in aws_iam_role.ecr_push : k => r.arn }
}
