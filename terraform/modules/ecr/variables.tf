variable "name_prefix" {
  description = "Prefijo para nombres de recursos (ej. votium-development)"
  type        = string
}

variable "common_tags" {
  description = "Mapa de tags estándar del proyecto"
  type        = map(string)
  default     = {}
}

variable "repositories" {
  description = "Mapa de repositorios ECR (clave = nombre corto, valor = descripción)"
  type        = map(string)
}

variable "image_tag_mutability" {
  description = "Mutabilidad de etiquetas: IMMUTABLE o MUTABLE"
  type        = string
  default     = "IMMUTABLE_WITH_EXCLUSION_FILTER"
}

variable "scan_on_push" {
  description = "Escanear imágenes automáticamente al subirlas"
  type        = bool
  default     = true
}

variable "encryption_type" {
  description = "Tipo de cifrado para el repositorio ECR (AES256 o KMS)"
  type        = string
  default     = "AES256"
}

variable "force_delete" {
  description = "Permitir destrucción del repositorio aunque contenga imágenes"
  type        = bool
  default     = false
}

variable "retention_count" {
  description = "Número máximo de imágenes etiquetadas a conservar por repositorio"
  type        = number
  default     = 10
}
