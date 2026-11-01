# Zona privada: solo resuelve dentro de la VPC (pods, nodos y bastión)
resource "aws_route53_zone" "fabric" {
  name    = var.fabric_domain
  comment = "Red Fabric (privada)"

  vpc {
    vpc_id = var.vpc_id
  }

  force_destroy = false

  # Si más adelante asocias otras VPCs con aws_route53_zone_association,
  # añade: lifecycle { ignore_changes = [vpc] }
}
