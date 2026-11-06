variable "name" {
  description = "Prefijo de nombres (ej. votium-prod)"
  type        = string
}

variable "kms_key_arn" {
  type = string
}

variable "noncurrent_days" {
  type    = number
  default = 90
}
