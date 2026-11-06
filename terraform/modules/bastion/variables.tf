variable "name" {
  description = "Prefijo de nombres (ej. votium-prod)"
  type        = string
}

variable "cluster_name" {
  type = string
}

variable "kubernetes_version" {
  description = "Versión menor de Kubernetes (ej. 1.37), para elegir kubectl"
  type        = string
}

variable "region" {
  type = string
}

variable "subnet_id" {
  description = "Subnet privada de aplicación"
  type        = string
}

variable "security_group_id" {
  type = string
}

variable "instance_profile_name" {
  type = string
}

variable "instance_type" {
  type    = string
  default = "t4g.small"
}

variable "root_volume_size" {
  type    = number
  default = 30
}

variable "kms_key_arn" {
  type = string
}

variable "artifacts_bucket" {
  description = "Bucket de build (para sync-cluster-env)"
  type        = string
}
