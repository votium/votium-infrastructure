output "repository_urls" {
  description = "URLs completas de los repositorios ECR por componente"
  value = {
    for name, repo in aws_ecr_repository.this :
    name => repo.repository_url
  }
}

output "repository_arns" {
  description = "ARNs de los repositorios ECR por componente"
  value = {
    for name, repo in aws_ecr_repository.this :
    name => repo.arn
  }
}

output "repository_names" {
  description = "Nombres de los repositorios ECR por componente"
  value = {
    for name, repo in aws_ecr_repository.this :
    name => repo.name
  }
}
