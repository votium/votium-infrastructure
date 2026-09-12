variable "vpc_cidr" {
  description = "Bloque CIDR de la VPC"
  type        = string
}

variable "availability_zones" {
  description = "Lista de zonas de disponibilidad"
  type        = list(string)
}

variable "public_subnet_cidrs" {
  description = "Lista de CIDR para subnets públicas"
  type        = list(string)
}

variable "private_subnet_cidrs" {
  description = "Lista de CIDR para subnets privadas"
  type        = list(string)
}

variable "enable_vpn_gateway" {
  description = "Habilitar VPN Gateway"
  type        = bool
  default     = false
}

variable "enable_nat_gateway" {
  description = "Habilitar NAT Gateway(es) para egress a internet desde subnets privadas"
  type        = bool
  default     = false
}

variable "nat_gateway_per_az" {
  description = "Desplegar un NAT Gateway por AZ (alta disponibilidad) en lugar de uno único"
  type        = bool
  default     = false
}

variable "enable_flow_logs" {
  description = "Habilitar VPC Flow Logs"
  type        = bool
  default     = false
}

variable "flow_logs_retention_days" {
  description = "Días de retención de VPC Flow Logs"
  type        = number
  default     = 7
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
