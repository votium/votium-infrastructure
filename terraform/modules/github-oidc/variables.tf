variable "name" {
  description = "Prefijo de nombres (ej. votium-prod)"
  type        = string
}

variable "ecr_repository_arns" {
  description = "Mapa nombre ECR => ARN (output del módulo ecr)"
  type        = map(string)
}

variable "roles" {
  description = "Un rol por repo de GitHub, con los repos ECR a los que puede publicar"
  type = map(object({
    github_repo      = string # "organizacion/repositorio"
    ecr_repositories = list(string)
  }))

  validation {
    condition = alltrue([
      for r in values(var.roles) :
      can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", r.github_repo)) && !strcontains(upper(r.github_repo), "CAMBIAR")
    ])
    error_message = "Cada github_repo debe tener el formato organizacion/repositorio y no puede contener el texto CAMBIAR."
  }
}

variable "allowed_refs" {
  description = "Refs de Git que pueden asumir el rol (admite comodines de StringLike)"
  type        = list(string)
  default     = ["refs/heads/main", "refs/tags/v*"]
}
