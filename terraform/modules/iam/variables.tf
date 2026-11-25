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

variable "artifacts_bucket_arn" {
  type = string
}

variable "fabric_secrets_prefix" {
  type    = string
  default = "votium/fabric"
}

variable "bastion_ecr_push_repositories" {
  description = "Repos ECR (admite *) donde el bastión puede publicar"
  type        = list(string)
  default     = ["votium/fabric-*", "votium/couchdb", "votium/k8s-fabric-peer"]
}

variable "bastion_ecr_read_repositories" {
  description = "Repos ECR (admite *) que el bastión solo lee"
  type        = list(string)
  default     = ["votium/cc-*"]
}

variable "api_config_secret_name" {
  description = "Nombre del secreto de configuración de Votium API en Secrets Manager"
  type        = string
}
