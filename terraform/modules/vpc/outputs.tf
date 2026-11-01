output "vpc_id" {
  value = module.this.vpc_id
}

output "vpc_cidr_block" {
  value = module.this.vpc_cidr_block
}

output "public_subnet_ids" {
  value = module.this.public_subnets
}

output "private_subnet_ids" {
  description = "Subnets de aplicación (nodos EKS), en el orden de var.azs"
  value       = module.this.private_subnets
}

output "database_subnet_ids" {
  value = module.this.database_subnets
}

output "database_subnet_group_name" {
  value = module.this.database_subnet_group_name
}

output "private_route_table_ids" {
  value = module.this.private_route_table_ids
}

output "nat_public_ips" {
  value = module.this.nat_public_ips
}
