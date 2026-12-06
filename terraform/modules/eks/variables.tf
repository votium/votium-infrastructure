variable "cluster_name" {
  type = string
}

variable "kubernetes_version" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "azs" {
  description = "AZs en el mismo orden que private_subnet_ids"
  type        = list(string)
}

variable "private_subnet_ids" {
  description = "Subnets de aplicación, una por AZ, en el orden de azs"
  type        = list(string)
}

variable "cluster_role_arn" {
  type = string
}

variable "node_role_arn" {
  type = string
}

variable "bastion_role_arn" {
  type = string
}

variable "kms_key_arn" {
  type = string
}

variable "app_security_group_id" {
  description = "SG adicional de los nodos (origen permitido para RDS y NLB)"
  type        = string
}

variable "bastion_security_group_id" {
  type = string
}

variable "ebs_csi_role_arn" {
  type = string
}

variable "lb_controller_role_arn" {
  type = string
}

variable "public_access_cidrs" {
  type = list(string)
}

variable "node_instance_types" {
  type = list(string)
}

variable "node_ami_type" {
  type = string
}

variable "node_min_size" {
  description = "Mínimo POR node group"
  type        = number
}

variable "node_desired_size" {
  type = number
}

variable "node_max_size" {
  type = number
}

variable "node_disk_size" {
  description = "Volumen raíz (GB) de cada nodo"
  type        = number
  default     = 50
}

variable "log_retention_days" {
  type    = number
  default = 30
}

variable "backend_role_arn" {
  description = "IAM Role asociado al ServiceAccount del backend"
  type        = string
}

variable "external_secrets_role_arn" {
  description = "IAM Role asociado al ServiceAccount de External Secrets Operator"
  type        = string
}

# ------------------------------------------------------------------
# Node group Graviton multi-AZ (m6g.medium)
# ------------------------------------------------------------------

variable "graviton_min_size" {
  description = "Mínimo de nodos del grupo Graviton"
  type        = number
  default     = 2

  validation {
    condition     = var.graviton_min_size >= 2
    error_message = "El grupo Graviton necesita al menos 2 nodos."
  }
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
  description = "Volumen raíz (GB) de los nodos Graviton"
  type        = number
  default     = 20
}

# ------------------------------------------------------------------
# Grupo de nodos para pruebas de carga (K6)
# ------------------------------------------------------------------

variable "loadtest_instance_types" {
  description = "Tipos de instancia (Graviton, no burstable) del node group de pruebas de carga"
  type        = list(string)
  default     = ["c7g.xlarge"]
}

variable "loadtest_min_size" {
  description = "Mínimo de nodos del grupo loadtest (0 para no pagar en reposo)"
  type        = number
  default     = 0
}

variable "loadtest_desired_size" {
  description = "Nodos deseados del grupo loadtest al crearlo"
  type        = number
  default     = 0
}

variable "loadtest_max_size" {
  description = "Máximo de nodos del grupo loadtest"
  type        = number
  default     = 2
}

variable "loadtest_disk_size" {
  description = "Tamaño de disco (GiB) de los nodos loadtest"
  type        = number
  default     = 30
}
