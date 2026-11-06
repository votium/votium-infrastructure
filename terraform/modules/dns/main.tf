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

data "aws_lb" "fabric" {
  count = var.nlb_name == null ? 0 : 1
  name  = var.nlb_name
}

resource "aws_route53_record" "fabric_wildcard" {
  count   = var.nlb_name == null ? 0 : 1
  zone_id = aws_route53_zone.fabric.zone_id
  name    = "*.${var.fabric_domain}"
  type    = "A"

  alias {
    name                   = data.aws_lb.fabric[0].dns_name
    zone_id                = data.aws_lb.fabric[0].zone_id
    evaluate_target_health = false
  }
}
