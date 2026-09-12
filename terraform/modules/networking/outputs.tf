output "vpc_id" {
  description = "ID de la VPC"
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "CIDR de la VPC"
  value       = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  description = "Lista de IDs de subnets públicas"
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "Lista de IDs de subnets privadas"
  value       = aws_subnet.private[*].id
}

output "public_subnet_cidrs" {
  description = "Lista de CIDR de subnets públicas"
  value       = aws_subnet.public[*].cidr_block
}

output "private_subnet_cidrs" {
  description = "Lista de CIDR de subnets privadas"
  value       = aws_subnet.private[*].cidr_block
}

output "public_route_table_id" {
  description = "ID de la tabla de rutas pública"
  value       = aws_route_table.public.id
}

output "private_route_table_ids" {
  description = "Lista de IDs de tablas de rutas privadas"
  value       = aws_route_table.private[*].id
}

output "availability_zones" {
  description = "Zonas de disponibilidad utilizadas"
  value       = var.availability_zones
}

output "s3_gateway_endpoint_id" {
  description = "ID del VPC Endpoint para S3 (Gateway)"
  value       = aws_vpc_endpoint.s3.id
}

output "nat_gateway_ids" {
  description = "IDs de los NAT Gateways (vacío si deshabilitados)"
  value       = aws_nat_gateway.this[*].id
}

output "nat_gateway_enabled" {
  description = "Indica si el egress por NAT a internet está habilitado"
  value       = var.enable_nat_gateway
}
