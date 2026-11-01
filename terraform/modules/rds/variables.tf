variable "name" {
  description = "Prefijo de nombres (ej. votium-prod)"
  type        = string
}

variable "db_subnet_group_name" {
  type = string
}

variable "security_group_id" {
  description = "SG de RDS (ingress 5432 solo desde el SG app)"
  type        = string
}

variable "kms_key_arn" {
  description = "CMK para almacenamiento, Performance Insights y secreto"
  type        = string
}

variable "engine_version" {
  type    = string
  default = "17"
}

variable "instance_class" {
  type    = string
  default = "db.m6g.large"
}

variable "allocated_storage" {
  type    = number
  default = 50
}

variable "max_allocated_storage" {
  type    = number
  default = 200
}

variable "db_name" {
  type    = string
  default = "votium"
}

variable "username" {
  type    = string
  default = "votium_admin"
}

variable "backup_retention_period" {
  type    = number
  default = 7
}
