variable "project_name" {
  description = "Nombre del proyecto"
  type        = string
  default     = "votium"
}

variable "environment" {
  description = "Entorno de despliegue (development, production)"
  type        = string
  default     = "development"
}

variable "aws_region" {
  description = "Región de AWS donde se desplegarán los recursos"
  type        = string
  default     = "us-east-2"
}

variable "vpc_cidr" {
  description = "Bloque CIDR de la VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "Lista de zonas de disponibilidad para desplegar subnets"
  type        = list(string)
  default     = ["us-east-2a", "us-east-2b", "us-east-2c"]
}

variable "public_subnet_cidrs" {
  description = "Lista de CIDR para subnets públicas (debe coincidir con availability_zones)"
  type        = list(string)
  default     = ["10.0.1.0/24", "10.0.2.0/24", "10.0.3.0/24"]
}

variable "private_subnet_cidrs" {
  description = "Lista de CIDR para subnets privadas (debe coincidir con availability_zones)"
  type        = list(string)
  default     = ["10.0.10.0/24", "10.0.11.0/24", "10.0.12.0/24"]
}

variable "enable_vpn_gateway" {
  description = "Habilitar VPN Gateway"
  type        = bool
  default     = false
}

variable "enable_flow_logs" {
  description = "Habilitar VPC Flow Logs"
  type        = bool
  default     = false
}

variable "flow_logs_retention_days" {
  description = "Días de retención de VPC Flow Logs en CloudWatch"
  type        = number
  default     = 7
}

variable "allowed_ssh_cidrs" {
  description = "Lista de CIDR permitidos para acceso SSH (bastion/jump host)"
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Mapa adicional de tags para todos los recursos"
  type        = map(string)
  default     = {}
}

# ---------------------------------------------------------------------------
# ECR variables
# ---------------------------------------------------------------------------
variable "ecr_repositories" {
  description = "Mapa de repositorios ECR a crear (clave = nombre corto, valor = descripción)"
  type        = map(string)
  default = {
    frontend   = "Frontend application"
    backend    = "Backend API"
    chaincodes = "Hyperledger Fabric chaincodes"
  }
}

variable "ecr_image_retention_count" {
  description = "Número máximo de imágenes etiquetadas a conservar por repositorio ECR"
  type        = number
  default     = 10
}

variable "ecr_force_delete" {
  description = "Permitir eliminación forzada de repositorios ECR aunque contengan imágenes"
  type        = bool
  default     = false
}
