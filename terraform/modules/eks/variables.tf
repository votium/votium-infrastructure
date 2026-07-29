variable "name_prefix" {
  description = "Prefijo para nombres de recursos (ej. votium-development)"
  type        = string
}

variable "common_tags" {
  description = "Tags comunes para todos los recursos"
  type        = map(string)
  default     = {}
}

variable "vpc_id" {
  description = "ID de la VPC donde desplegar el cluster EKS"
  type        = string
}

variable "private_subnet_ids" {
  description = "Lista de IDs de subnets privadas para el plano de control y nodos"
  type        = list(string)
}

variable "cluster_security_group_id" {
  description = "ID del Security Group del plano de control EKS"
  type        = string
}

variable "node_security_group_id" {
  description = "ID del Security Group de los nodos workers EKS"
  type        = string
}

variable "cluster_version" {
  description = "Version de Kubernetes para el cluster EKS"
  type        = string
  default     = "1.35"
}

variable "cluster_name" {
  description = "Nombre del cluster EKS (si es null, se genera desde name_prefix)"
  type        = string
  default     = null
}

variable "node_instance_types" {
  description = "Lista de tipos de instancia para los nodos workers"
  type        = list(string)
  default     = ["m7i-flex.large"]
}

variable "node_desired_size" {
  description = "Numero deseado de nodos workers"
  type        = number
  default     = 2
}

variable "node_min_size" {
  description = "Numero minimo de nodos workers"
  type        = number
  default     = 2
}

variable "node_max_size" {
  description = "Numero maximo de nodos workers"
  type        = number
  default     = 4
}

variable "endpoint_public_access" {
  description = "Habilitar acceso publico al endpoint de la API de Kubernetes"
  type        = bool
  default     = true
}

variable "endpoint_private_access" {
  description = "Habilitar acceso privado al endpoint de la API de Kubernetes"
  type        = bool
  default     = true
}

variable "public_access_cidrs" {
  description = "Lista de CIDR permitidos para acceso publico al endpoint de la API"
  type        = list(string)
  default     = []
}
