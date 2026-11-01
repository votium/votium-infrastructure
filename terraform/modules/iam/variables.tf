variable "name" {
  description = "Prefijo de nombres (ej. votium-prod)"
  type        = string
}

variable "cluster_name" {
  description = "Nombre del clúster EKS (se usa para construir su ARN)"
  type        = string
}

variable "kms_key_arn" {
  description = "ARN de la CMK (EBS, secrets de EKS)"
  type        = string
}
