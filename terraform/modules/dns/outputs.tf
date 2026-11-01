output "fabric_zone_id" {
  value = aws_route53_zone.fabric.zone_id
}

output "fabric_domain" {
  value = aws_route53_zone.fabric.name
}
