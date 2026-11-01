output "endpoint" {
  value = module.db.db_instance_endpoint
}

output "address" {
  value = module.db.db_instance_address
}

output "port" {
  value = module.db.db_instance_port
}

output "db_name" {
  value = module.db.db_instance_name
}

output "master_user_secret_arn" {
  description = "Secreto con usuario y contraseña (gestionado por RDS)"
  value       = module.db.db_instance_master_user_secret_arn
}

output "instance_arn" {
  value = module.db.db_instance_arn
}
