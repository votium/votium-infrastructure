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
