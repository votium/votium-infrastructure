# ---------------------------------------------------------------------------
# Security Group: ALB
# Permite tráfico HTTP/HTTPS desde Internet hacia el Load Balancer
# ---------------------------------------------------------------------------
resource "aws_security_group" "alb" {
  name_prefix = "${var.name_prefix}-alb-"
  description = "Security Group for Application Load Balancer"
  vpc_id      = var.vpc_id

  ingress {
    description = "HTTP from Internet"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS from Internet"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-alb"
  })
}

# ---------------------------------------------------------------------------
# Security Group: EKS Cluster (plano de control)
# Permite acceso a la API de Kubernetes desde la VPC
# ---------------------------------------------------------------------------
resource "aws_security_group" "eks_cluster" {
  name_prefix = "${var.name_prefix}-eks-cluster-"
  description = "Security Group for EKS cluster control plane"
  vpc_id      = var.vpc_id

  ingress {
    description = "Kubernetes API from VPC"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = concat([var.vpc_cidr], var.private_subnet_cidrs)
  }

  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-eks-cluster"
  })
}

# ---------------------------------------------------------------------------
# Security Group: EKS Nodes (workers)
# Permite comunicación entre el plano de control y los nodos
# ---------------------------------------------------------------------------
resource "aws_security_group" "eks_nodes" {
  name_prefix = "${var.name_prefix}-eks-nodes-"
  description = "Security Group for EKS worker nodes"
  vpc_id      = var.vpc_id

  ingress {
    description     = "Node communication from EKS cluster"
    from_port       = 1025
    to_port         = 65535
    protocol        = "tcp"
    security_groups = [aws_security_group.eks_cluster.id]
  }

  ingress {
    description = "Kubernetes API access from private subnets"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = var.private_subnet_cidrs
  }

  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-eks-nodes"
  })
}

# ---------------------------------------------------------------------------
# Security Group: Bastion Host
# Permite acceso SSH desde IPs autorizadas
# ---------------------------------------------------------------------------
resource "aws_security_group" "bastion" {
  count = length(var.allowed_ssh_cidrs) > 0 ? 1 : 0

  name_prefix = "${var.name_prefix}-bastion-"
  description = "Security Group for bastion/jump host"
  vpc_id      = var.vpc_id

  ingress {
    description = "SSH from trusted CIDRs"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = var.allowed_ssh_cidrs
  }

  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-bastion"
  })
}

# ---------------------------------------------------------------------------
# Security Group: Internal
# Permite todo el tráfico interno dentro de la VPC
# ---------------------------------------------------------------------------
resource "aws_security_group" "internal" {
  name_prefix = "${var.name_prefix}-internal-"
  description = "Security Group for internal service-to-service communication"
  vpc_id      = var.vpc_id

  ingress {
    description = "All internal traffic from VPC"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [var.vpc_cidr]
  }

  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-internal"
  })
}

# ---------------------------------------------------------------------------
# Security Group: RDS
# Permite acceso a bases de datos desde las subnets privadas
# ---------------------------------------------------------------------------
resource "aws_security_group" "rds" {
  name_prefix = "${var.name_prefix}-rds-"
  description = "Security Group for RDS instances"
  vpc_id      = var.vpc_id

  ingress {
    description = "PostgreSQL from private subnets"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = var.private_subnet_cidrs
  }

  ingress {
    description = "MySQL from private subnets"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = var.private_subnet_cidrs
  }

  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-rds"
  })
}
