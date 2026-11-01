variable "name" {
  description = "Prefijo de nombres (ej. votium-prod)"
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "traefik_target_port" {
  description = "Puerto del contenedor de Traefik al que apunta el NLB (target-type ip)"
  type        = number
  default     = 8443
}

variable "kms_deletion_window_days" {
  type    = number
  default = 30
}
