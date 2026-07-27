variable "vpc_id" {
  description = "ID de la VPC donde crear los Security Groups"
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR de la VPC para reglas de tráfico interno"
  type        = string
}

variable "private_subnet_cidrs" {
  description = "Lista de CIDR de subnets privadas"
  type        = list(string)
}

variable "allowed_ssh_cidrs" {
  description = "Lista de CIDR permitidos para acceso SSH"
  type        = list(string)
  default     = []
}

variable "name_prefix" {
  description = "Prefijo para nombres de recursos"
  type        = string
}

variable "common_tags" {
  description = "Tags comunes para todos los recursos"
  type        = map(string)
  default     = {}
}
