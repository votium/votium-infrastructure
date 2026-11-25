variable "region" {
  description = "Región de AWS"
  type        = string
}

variable "account_id" {
  description = "ID de la cuenta AWS permitida"
  type        = string
}

variable "project" {
  type = string
}

variable "environment" {
  type = string
}

variable "cluster_name" {
  description = "Nombre del clúster EKS"
  type        = string
}

variable "vpc_cidr" {
  type = string
}

variable "eks_public_access_cidrs" {
  description = "CIDRs con acceso al endpoint público de EKS"
  type        = list(string)

  validation {
    condition     = !contains(var.eks_public_access_cidrs, "0.0.0.0/0")
    error_message = "No se permite 0.0.0.0/0 en el endpoint público de EKS."
  }
}

variable "node_instance_types" {
  type = list(string)
}

variable "node_ami_type" {
  description = "AMI del node group (ARM64 para instancias Graviton)"
  type        = string
}

variable "node_min_size" {
  type = number
}

variable "node_desired_size" {
  type = number
}

variable "node_max_size" {
  type = number
}

variable "ecr_repositories" {
  description = "Repositorios ECR a crear"
  type        = list(string)
}

variable "ecr_mutable_repositories" {
  description = "Repos ECR con tags mutables (por defecto ninguno)"
  type        = list(string)
  default     = []
}

variable "rds_engine_version" {
  type = string
}

variable "rds_instance_class" {
  type = string
}

variable "rds_allocated_storage" {
  type = number
}

variable "rds_max_allocated_storage" {
  type = number
}

variable "rds_db_name" {
  type = string
}

variable "rds_username" {
  type = string
}

variable "kubernetes_version" {
  type = string
}

variable "node_disk_size" {
  type = number
}

variable "eks_log_retention_days" {
  type = number
}

variable "github_ecr_roles" {
  type = map(object({
    github_repo      = string
    ecr_repositories = list(string)
    allowed_refs     = optional(list(string), ["refs/heads/main"])
  }))
}

variable "bastion_instance_type" {
  type = string
}

variable "fabric_domain" {
  type = string
}

variable "fabric_nlb_created" {
  description = "false en la primera pasada; true cuando Traefik ya creó el NLB"
  type        = bool
  default     = false
}

variable "create_rds" {
  description = "false para desplegar sin la base de datos"
  type        = bool
  default     = true
}

variable "graviton_min_size" {
  type    = number
  default = 2
}

variable "graviton_desired_size" {
  type    = number
  default = 2
}

variable "graviton_max_size" {
  type    = number
  default = 6
}

variable "graviton_disk_size" {
  type    = number
  default = 20
}
