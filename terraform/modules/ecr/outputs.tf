output "repository_urls" {
  description = "Mapa nombre => URL del repositorio"
  value       = { for k, m in module.repo : k => m.repository_url }
}

output "repository_arns" {
  description = "Mapa nombre => ARN (los usa el módulo github-oidc)"
  value       = { for k, m in module.repo : k => m.repository_arn }
}
