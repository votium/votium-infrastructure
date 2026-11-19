# ------------------------------------------------------------------
# Security groups (solo contenedores; las reglas van como recursos aparte)
# ------------------------------------------------------------------
resource "aws_security_group" "nlb" {
  name        = "${var.name}-nlb"
  description = "NLB interno (Traefik): 443 desde bastion y nodos"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-nlb" }
}

resource "aws_security_group" "app" {
  name        = "${var.name}-app"
  description = "Nodos EKS (capa de aplicacion): se adjunta a los node groups"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-app" }
}

resource "aws_security_group" "rds" {
  name        = "${var.name}-rds"
  description = "RDS PostgreSQL: solo desde la capa de aplicacion"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-rds" }
}

resource "aws_security_group" "bastion" {
  name        = "${var.name}-bastion"
  description = "Bastion (acceso por SSM, sin ingress)"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-bastion" }
}

# ------------------------------------------------------------------
# NLB
# ------------------------------------------------------------------
resource "aws_vpc_security_group_ingress_rule" "nlb_from_bastion" {
  security_group_id            = aws_security_group.nlb.id
  description                  = "HTTPS desde el bastion"
  referenced_security_group_id = aws_security_group.bastion.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_vpc_security_group_ingress_rule" "nlb_from_app" {
  security_group_id            = aws_security_group.nlb.id
  description                  = "HTTPS desde pods (resolucion de *.fabric via NLB)"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_vpc_security_group_egress_rule" "nlb_to_app" {
  security_group_id            = aws_security_group.nlb.id
  description                  = "Trafico y health checks hacia Traefik"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = var.traefik_target_port
  to_port                      = var.traefik_target_port
}

# ------------------------------------------------------------------
# Nodos (app)
# ------------------------------------------------------------------
resource "aws_vpc_security_group_ingress_rule" "app_from_nlb" {
  security_group_id            = aws_security_group.app.id
  description                  = "NLB hacia Traefik"
  referenced_security_group_id = aws_security_group.nlb.id
  ip_protocol                  = "tcp"
  from_port                    = var.traefik_target_port
  to_port                      = var.traefik_target_port
}

resource "aws_vpc_security_group_egress_rule" "app_all" {
  security_group_id = aws_security_group.app.id
  description       = "Salida libre (NAT, RDS, NLB, API de EKS)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "app_https_self" {
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.app.id
  description                  = "HTTPS entre nodos (Traefik hacia las CAs de Fabric)"
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

# ------------------------------------------------------------------
# RDS
# ------------------------------------------------------------------
resource "aws_vpc_security_group_ingress_rule" "rds_from_app" {
  security_group_id            = aws_security_group.rds.id
  description                  = "PostgreSQL desde la capa de aplicacion"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_vpc_security_group_ingress_rule" "rds_from_bastion" {
  security_group_id            = aws_security_group.rds.id
  description                  = "PostgreSQL desde la capa de bastion"
  referenced_security_group_id = aws_security_group.bastion.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

# ------------------------------------------------------------------
# Bastion
# ------------------------------------------------------------------
resource "aws_vpc_security_group_egress_rule" "bastion_https" {
  security_group_id = aws_security_group.bastion.id
  description       = "SSM, API de EKS y NLB (443)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_egress_rule" "bastion_http" {
  security_group_id = aws_security_group.bastion.id
  description       = "Descarga de paquetes"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_egress_rule" "bastion_postgresql" {
  security_group_id            = aws_security_group.bastion.id
  description                  = "PostgreSQL hacia RDS"
  referenced_security_group_id = aws_security_group.rds.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}
