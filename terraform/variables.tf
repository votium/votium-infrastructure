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

variable "enable_nat_gateway" {
  description = "Habilitar NAT Gateway(s) para egress a Internet desde subnets privadas"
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
    postgres   = "PostgreSQL database"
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

# ---------------------------------------------------------------------------
# EKS variables
# ---------------------------------------------------------------------------
variable "eks_cluster_version" {
  description = "Versión de Kubernetes para el clúster EKS"
  type        = string
  default     = "1.35"
}

variable "eks_cluster_name" {
  description = "Nombre personalizado para el clúster EKS (si es null, se genera automáticamente)"
  type        = string
  default     = null
}

variable "eks_node_instance_types" {
  description = "Lista de tipos de instancia para los nodos workers EKS"
  type        = list(string)
  default     = ["m7i-flex.large"]
}

variable "eks_node_desired_size" {
  description = "Número deseado de nodos workers"
  type        = number
  default     = 2
}

variable "eks_node_min_size" {
  description = "Número mínimo de nodos workers"
  type        = number
  default     = 2
}

variable "eks_node_max_size" {
  description = "Número máximo de nodos workers"
  type        = number
  default     = 4
}

variable "eks_endpoint_public_access" {
  description = "Habilitar acceso público al endpoint de la API de Kubernetes"
  type        = bool
  default     = true
}

variable "eks_endpoint_private_access" {
  description = "Habilitar acceso privado al endpoint de la API de Kubernetes"
  type        = bool
  default     = true
}

variable "eks_public_access_cidrs" {
  description = "Lista de CIDR permitidos para acceso público al endpoint de la API"
  type        = list(string)
  default     = []
}

# ---------------------------------------------------------------------------
# GitHub Actions IAM variables
# ---------------------------------------------------------------------------
variable "github_actions_repositories" {
  description = "Configuración de repositorios GitHub para OIDC federation con AWS"
  type = map(object({
    org    = string
    repo   = string
    branch = string
  }))
  default = {
    votium-api = {
      org    = "votium"
      repo   = "votium-api"
      branch = "develop"
    }
  }
}
