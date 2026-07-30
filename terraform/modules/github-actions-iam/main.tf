data "tls_certificate" "github" {
  url = "https://token.actions.githubusercontent.com"
}

data "aws_caller_identity" "current" {}

locals {
  role_names = {
    for k, v in var.github_actions_repositories :
    k => "${var.name_prefix}-github-actions-${k}-role"
  }
}

# ---------------------------------------------------------------------------
# OIDC Provider para GitHub Actions (único por cuenta)
# ---------------------------------------------------------------------------
resource "aws_iam_openid_connect_provider" "github" {
  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.github.certificates[0].sha1_fingerprint]

  tags = merge(var.common_tags, {
    Name = "${var.name_prefix}-github-actions-oidc"
  })
}

# ---------------------------------------------------------------------------
# Trust policies (una por repositorio)
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "trust" {
  for_each = var.github_actions_repositories

  statement {
    effect = "Allow"
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }
    actions = ["sts:AssumeRoleWithWebIdentity"]
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${each.value.org}/${each.value.repo}:ref:refs/heads/${each.value.branch}"]
    }
  }
}

# ---------------------------------------------------------------------------
# IAM Roles (uno por repositorio)
# ---------------------------------------------------------------------------
resource "aws_iam_role" "github_actions" {
  for_each = var.github_actions_repositories

  name               = local.role_names[each.key]
  assume_role_policy = data.aws_iam_policy_document.trust[each.key].json

  tags = merge(var.common_tags, {
    Name       = local.role_names[each.key]
    Repository = "${each.value.org}/${each.value.repo}"
  })
}

# ---------------------------------------------------------------------------
# IAM Policies para ECR (una por rol)
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "ecr" {
  for_each = var.github_actions_repositories

  statement {
    effect = "Allow"
    actions = [
      "ecr:GetAuthorizationToken",
      "ecr:BatchCheckLayerAvailability",
      "ecr:PutImage",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:BatchGetImage",
      "ecr:DescribeImages",
      "ecr:StartImageScan",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "ecr" {
  for_each = var.github_actions_repositories

  role   = aws_iam_role.github_actions[each.key].name
  name   = "${local.role_names[each.key]}-ecr-policy"
  policy = data.aws_iam_policy_document.ecr[each.key].json
}
