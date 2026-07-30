variable "name_prefix" {
  description = "Prefijo para nombres de recursos (ej. votium-development)"
  type        = string
}

variable "common_tags" {
  description = "Tags comunes para todos los recursos"
  type        = map(string)
  default     = {}
}

variable "github_actions_repositories" {
  description = <<EOF
  Mapa de repositorios GitHub que necesitan acceso OIDC a AWS.
  Cada entrada crea un IAM Role independiente con su trust policy.
  La clave del mapa se usa como identificador único para nombrar el rol.
  EOF
  type = map(object({
    org    = string
    repo   = string
    branch = string
  }))
}
