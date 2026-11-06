variable "fabric_domain" {
  description = "Dominio de la red Fabric (DOMAIN). No debe cambiar después de generar certificados."
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "nlb_name" {
  description = "Nombre del NLB de Traefik. null = aún no existe (primera pasada)."
  type        = string
  default     = null
}
