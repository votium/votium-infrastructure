module "this" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.0"

  name               = var.cluster_name
  kubernetes_version = var.kubernetes_version

  vpc_id                   = var.vpc_id
  subnet_ids               = var.private_subnet_ids
  control_plane_subnet_ids = var.private_subnet_ids

  # Endpoint público (solo tu IP) y privado (bastión y nodos)
  endpoint_public_access       = true
  endpoint_private_access      = true
  endpoint_public_access_cidrs = var.public_access_cidrs

  # Roles propios (Fase 5)
  create_iam_role = false
  iam_role_arn    = var.cluster_role_arn

  # Secrets de Kubernetes cifrados con la CMK
  create_kms_key = false
  encryption_config = {
    provider_key_arn = var.kms_key_arn
    resources        = ["secrets"]
  }

  # Pod Identity en lugar de IRSA
  enable_irsa = false

  # Logs del control plane
  enabled_log_types                      = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
  cloudwatch_log_group_retention_in_days = var.log_retention_days

  # Access entries (sin aws-auth)
  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = true

  access_entries = {
    bastion = {
      principal_arn = var.bastion_role_arn

      policy_associations = {
        admin = {
          policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = {
            type = "cluster"
          }
        }
      }
    }
  }

  # Add-ons gestionados
  addons = {
    eks-pod-identity-agent = {
      most_recent    = true
      before_compute = true
    }

    kube-proxy = {
      most_recent = true
    }

    vpc-cni = {
      most_recent    = true
      before_compute = true
      configuration_values = jsonencode({
        enableNetworkPolicy = "true"
      })
    }

    coredns = {
      most_recent = true
    }

    aws-ebs-csi-driver = {
      most_recent = true
      pod_identity_association = [{
        role_arn        = var.ebs_csi_role_arn
        service_account = "ebs-csi-controller-sa"
      }]
    }

    metrics-server = {
      most_recent = true
    }
  }

  # Un node group por AZ, con una sola subnet cada uno
  eks_managed_node_groups = merge({
    for idx, az in var.azs : az => {
      name            = "${var.cluster_name}-${az}"
      use_name_prefix = false

      subnet_ids = [var.private_subnet_ids[idx]]

      ami_type       = var.node_ami_type
      instance_types = var.node_instance_types
      capacity_type  = "ON_DEMAND"

      min_size     = var.node_min_size
      desired_size = var.node_desired_size
      max_size     = var.node_max_size

      update_config = {
        max_unavailable = 1
      }

      # Rol de nodos de la Fase 5
      create_iam_role = false
      iam_role_arn    = var.node_role_arn

      # SG "app" además del SG de nodos que crea el módulo
      vpc_security_group_ids = [var.app_security_group_id]

      block_device_mappings = {
        xvda = {
          device_name = "/dev/xvda"
          ebs = {
            volume_size           = var.node_disk_size
            volume_type           = "gp3"
            encrypted             = true
            kms_key_id            = var.kms_key_arn
            delete_on_termination = true
          }
        }
      }

      # IMDSv2 obligatorio; los pods no llegan al metadata del nodo
      metadata_options = {
        http_endpoint               = "enabled"
        http_tokens                 = "required"
        http_put_response_hop_limit = 1
      }
    }
    }, {
    # Grupo Graviton multi-AZ: un solo node group sobre las 3 subnets
    graviton = {
      name            = "${var.cluster_name}-m6g"
      use_name_prefix = false

      subnet_ids = var.private_subnet_ids

      ami_type       = "AL2023_ARM_64_STANDARD"
      instance_types = ["m6g.medium"]
      capacity_type  = "ON_DEMAND"

      min_size     = var.graviton_min_size
      desired_size = var.graviton_desired_size
      max_size     = var.graviton_max_size

      update_config = {
        max_unavailable = 1
      }

      create_iam_role = false
      iam_role_arn    = var.node_role_arn

      vpc_security_group_ids = [var.app_security_group_id]

      block_device_mappings = {
        xvda = {
          device_name = "/dev/xvda"
          ebs = {
            volume_size           = var.graviton_disk_size
            volume_type           = "gp3"
            encrypted             = true
            kms_key_id            = var.kms_key_arn
            delete_on_termination = true
          }
        }
      }

      metadata_options = {
        http_endpoint               = "enabled"
        http_tokens                 = "required"
        http_put_response_hop_limit = 1
      }
    }
  })
}

# Bastión -> API de EKS (endpoint privado)
resource "aws_vpc_security_group_ingress_rule" "cluster_from_bastion" {
  security_group_id            = module.this.cluster_security_group_id
  description                  = "API de Kubernetes desde el bastion"
  referenced_security_group_id = var.bastion_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

# AWS Load Balancer Controller: el ServiceAccount lo crea Helm (Fase 11)
resource "aws_eks_pod_identity_association" "lb_controller" {
  cluster_name    = module.this.cluster_name
  namespace       = "kube-system"
  service_account = "aws-load-balancer-controller"
  role_arn        = var.lb_controller_role_arn
}


# ------------------------------------------------------------------
# Backend: acceso a llaves de blind signature
# ------------------------------------------------------------------

resource "aws_eks_pod_identity_association" "backend" {
  cluster_name    = module.this.cluster_name
  namespace       = "backend"
  service_account = "backend"
  role_arn        = var.backend_role_arn
}

# ------------------------------------------------------------------
# External Secrets Operator: lectura de configuración
# ------------------------------------------------------------------

resource "aws_eks_pod_identity_association" "external_secrets" {
  cluster_name    = module.this.cluster_name
  namespace       = "external-secrets"
  service_account = "external-secrets"
  role_arn        = var.external_secrets_role_arn
}
