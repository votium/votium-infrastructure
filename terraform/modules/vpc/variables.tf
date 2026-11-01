variable "name" {
  description = "Prefijo de nombres (ej. votium-prod)"
  type        = string
}

variable "cidr" {
  description = "CIDR de la VPC"
  type        = string
}

variable "azs" {
  description = "Zonas de disponibilidad (se espera 3)"
  type        = list(string)
}

variable "cluster_name" {
  description = "Nombre del clúster EKS, para los tags de las subnets"
  type        = string
}
