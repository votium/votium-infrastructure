data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

locals {
  partition   = data.aws_partition.current.partition
  cluster_arn = "arn:${local.partition}:eks:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:cluster/${var.cluster_name}"

  managed_policy_prefix = "arn:${local.partition}:iam::aws:policy"
}

# ------------------------------------------------------------------
# Rol del plano de control de EKS
# ------------------------------------------------------------------
data "aws_iam_policy_document" "cluster_assume" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "Service"
      identifiers = ["eks.amazonaws.com"]
    }
  }
}

data "aws_secretsmanager_secret" "api_config" {
  name = var.api_config_secret_name
}

resource "aws_iam_role" "cluster" {
  name               = "${var.name}-eks-cluster"
  assume_role_policy = data.aws_iam_policy_document.cluster_assume.json
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "${local.managed_policy_prefix}/AmazonEKSClusterPolicy"
}

# Cifrado de secrets de Kubernetes con la CMK
data "aws_iam_policy_document" "cluster_encryption" {
  statement {
    actions = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:ListGrants",
      "kms:DescribeKey",
    ]
    resources = [var.kms_key_arn]
  }
}

resource "aws_iam_role_policy" "cluster_encryption" {
  name   = "kms-secrets-encryption"
  role   = aws_iam_role.cluster.id
  policy = data.aws_iam_policy_document.cluster_encryption.json
}

# ------------------------------------------------------------------
# Rol de los nodos (compartido por los 3 node groups)
# ------------------------------------------------------------------
data "aws_iam_policy_document" "node_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "node" {
  name               = "${var.name}-eks-node"
  assume_role_policy = data.aws_iam_policy_document.node_assume.json
}

resource "aws_iam_role_policy_attachment" "node" {
  for_each = toset([
    "AmazonEKSWorkerNodePolicy",
    "AmazonEKS_CNI_Policy",
    "AmazonEC2ContainerRegistryReadOnly",
    "AmazonSSMManagedInstanceCore",
  ])

  role       = aws_iam_role.node.name
  policy_arn = "${local.managed_policy_prefix}/${each.value}"
}

# ------------------------------------------------------------------
# Bastión (acceso por SSM, sin SSH)
# ------------------------------------------------------------------
data "aws_iam_policy_document" "bastion_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "bastion" {
  name               = "${var.name}-bastion"
  assume_role_policy = data.aws_iam_policy_document.bastion_assume.json
}

resource "aws_iam_role_policy_attachment" "bastion_ssm" {
  role       = aws_iam_role.bastion.name
  policy_arn = "${local.managed_policy_prefix}/AmazonSSMManagedInstanceCore"
}

# Para ejecutar `aws eks update-kubeconfig` desde el bastión
data "aws_iam_policy_document" "bastion_eks" {
  statement {
    actions   = ["eks:DescribeCluster"]
    resources = [local.cluster_arn]
  }
}

resource "aws_iam_role_policy" "bastion_eks" {
  name   = "eks-describe-cluster"
  role   = aws_iam_role.bastion.id
  policy = data.aws_iam_policy_document.bastion_eks.json
}

resource "aws_iam_instance_profile" "bastion" {
  name = "${var.name}-bastion"
  role = aws_iam_role.bastion.name
}

# ------------------------------------------------------------------
# Roles de Pod Identity (las associations se crean en la Fase 8)
# ------------------------------------------------------------------
module "ebs_csi_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.0"

  name            = "${var.name}-ebs-csi"
  use_name_prefix = false

  attach_aws_ebs_csi_policy = true
  aws_ebs_csi_kms_arns      = [var.kms_key_arn]
}

module "lb_controller_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.0"

  name            = "${var.name}-aws-lbc"
  use_name_prefix = false

  attach_aws_lb_controller_policy = true
}

locals {
  ecr_arn_prefix = "arn:${local.partition}:ecr:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:repository"
  fabric_secrets = "arn:${local.partition}:secretsmanager:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:secret:${var.fabric_secrets_prefix}/*"
}

data "aws_iam_policy_document" "bastion_deploy" {
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "EcrPush"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:CompleteLayerUpload",
      "ecr:DescribeImages",
      "ecr:GetDownloadUrlForLayer",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
    ]
    resources = [for r in var.bastion_ecr_push_repositories : "${local.ecr_arn_prefix}/${r}"]
  }

  statement {
    sid       = "EcrReadChaincode"
    actions   = ["ecr:DescribeImages", "ecr:BatchGetImage"]
    resources = [for r in var.bastion_ecr_read_repositories : "${local.ecr_arn_prefix}/${r}"]
  }

  statement {
    sid       = "BuildBucketList"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation", "s3:ListBucketVersions"]
    resources = [var.artifacts_bucket_arn]
  }

  statement {
    sid       = "BuildBucketObjects"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:AbortMultipartUpload"]
    resources = ["${var.artifacts_bucket_arn}/*"]
  }

  statement {
    sid = "FabricSecrets"
    actions = [
      "secretsmanager:CreateSecret",
      "secretsmanager:PutSecretValue",
      "secretsmanager:DescribeSecret",
      "secretsmanager:TagResource",
      "secretsmanager:GetSecretValue", # añadida: casi seguro necesitas leer lo que creas
    ]
    resources = [local.fabric_secrets]
  }

  statement {
    sid = "RdsSecrets"
    actions = [
      "secretsmanager:CreateSecret",
      "secretsmanager:DescribeSecret",
      "secretsmanager:GetSecretValue"
    ]
    resources = ["arn:aws:secretsmanager:us-east-1:205080701190:secret:rds!db-57b6dc63-0cf6-4c0b-99ef-34e05295c644-ywHpnX"]

  }

  statement {
    sid = "UseCmk"
    actions = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:ReEncrypt*",
      "kms:GenerateDataKey*",
      "kms:DescribeKey",
    ]
    resources = [var.kms_key_arn]
  }
}

resource "aws_iam_role_policy" "bastion_deploy" {
  name   = "fabric-deploy"
  role   = aws_iam_role.bastion.id
  policy = data.aws_iam_policy_document.bastion_deploy.json
}

# ------------------------------------------------------------------
# Permisos del backend para las llaves de blind signature
# ------------------------------------------------------------------

locals {
  backend_signing_secret_arn = "arn:${local.partition}:secretsmanager:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:secret:votium/election/*/signing-key-*"
}

data "aws_iam_policy_document" "backend_signing_secrets" {
  statement {
    sid     = "CreateElectionSigningSecrets"
    effect  = "Allow"
    actions = ["secretsmanager:CreateSecret"]

    resources = [local.backend_signing_secret_arn]

    condition {
      test     = "StringLike"
      variable = "secretsmanager:Name"
      values   = ["votium/election/*/signing-key"]
    }
  }

  statement {
    sid    = "ReadAndUpdateElectionSigningSecrets"
    effect = "Allow"

    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:PutSecretValue",
    ]

    resources = [local.backend_signing_secret_arn]
  }
}

# ------------------------------------------------------------------
# Permisos de External Secrets Operator
# ------------------------------------------------------------------

data "aws_iam_policy_document" "external_secrets" {
  statement {
    sid    = "ReadVotiumApiConfiguration"
    effect = "Allow"

    actions = [
      "secretsmanager:DescribeSecret",
      "secretsmanager:GetSecretValue",
    ]

    resources = [
      # Secretos de la aplicación
      "arn:aws:secretsmanager:us-east-1:205080701190:secret:votium/prod/api-nUKYbf",

      # Credenciales de Fabric - Org1
      "arn:aws:secretsmanager:us-east-1:205080701190:secret:votium/fabric/org1/api-identity-*",
      "arn:aws:secretsmanager:us-east-1:205080701190:secret:votium/fabric/org1/client-tls-*",
      "arn:aws:secretsmanager:us-east-1:205080701190:secret:votium/fabric/org1/connection-*",

      # Credenciales de Fabric - Org5
      "arn:aws:secretsmanager:us-east-1:205080701190:secret:votium/fabric/org5/api-identity-*",
      "arn:aws:secretsmanager:us-east-1:205080701190:secret:votium/fabric/org5/client-tls-*",
      "arn:aws:secretsmanager:us-east-1:205080701190:secret:votium/fabric/org5/connection-*"
    ]
  }
}


# ------------------------------------------------------------------
# EKS Pod Identity: Backend
# ------------------------------------------------------------------

module "backend_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.0"

  name            = "${var.name}-backend"
  use_name_prefix = false

  attach_custom_policy = true
  source_policy_documents = [
    data.aws_iam_policy_document.backend_signing_secrets.json
  ]
}

# ------------------------------------------------------------------
# EKS Pod Identity: External Secrets Operator
# ------------------------------------------------------------------

module "external_secrets_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.0"

  name            = "${var.name}-external-secrets"
  use_name_prefix = false

  attach_custom_policy = true
  source_policy_documents = [
    data.aws_iam_policy_document.external_secrets.json
  ]
}
