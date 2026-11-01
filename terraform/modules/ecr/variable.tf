variable "repositories" {
  description = "Nombres de los repositorios (ej. votium/backend)"
  type        = list(string)
}

variable "mutable_repositories" {
  description = "Subconjunto de repositories cuyos tags pueden sobrescribirse"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for r in var.mutable_repositories : contains(var.repositories, r)])
    error_message = "Todos los repos de mutable_repositories deben existir en repositories."
  }
}

variable "kms_key_arn" {
  description = "ARN de la CMK para cifrar los repositorios"
  type        = string
}

variable "untagged_expire_days" {
  type    = number
  default = 7
}

variable "max_tagged_images" {
  description = "Imágenes con tag a conservar por repositorio"
  type        = number
  default     = 30
}
