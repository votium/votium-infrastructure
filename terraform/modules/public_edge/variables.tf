variable "domain_name" {
  type    = string
  default = "votium.click"
}

variable "api_subdomain" {
  type    = string
  default = "api"
}

# null en la fase 1; el nombre del ALB en la fase 2
variable "alb_name" {
  type    = string
  default = null
}
