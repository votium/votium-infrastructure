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
    github_repo      = string
    ecr_repositories = list(string)
    allowed_refs     = optional(list(string), ["refs/heads/main"])
  }))

  validation {
    condition = alltrue([
      for r in values(var.roles) :
      can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", r.github_repo))
    ])
    error_message = "Cada github_repo debe tener el formato organizacion/repositorio (sin https://github.com/)."
  }

  validation {
    condition     = alltrue([for r in values(var.roles) : length(r.allowed_refs) > 0])
    error_message = "Cada rol necesita al menos un ref permitido."
  }
}
