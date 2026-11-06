# Solo puede existir un proveedor de GitHub por cuenta
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# ------------------------------------------------------------------
# Trust policy: solo los repos y refs indicados
# ------------------------------------------------------------------
data "aws_iam_policy_document" "assume" {
  for_each = var.roles

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [for ref in each.value.allowed_refs : "repo:${each.value.github_repo}:ref:${ref}"]
    }
  }
}

resource "aws_iam_role" "ecr_push" {
  for_each = var.roles

  name                 = "${var.name}-gha-${each.key}"
  description          = "GitHub Actions (${each.value.github_repo}): push a ECR"
  assume_role_policy   = data.aws_iam_policy_document.assume[each.key].json
  max_session_duration = 3600
}

# ------------------------------------------------------------------
# Permisos: solo push a los repos ECR de cada rol
# ------------------------------------------------------------------
data "aws_iam_policy_document" "ecr_push" {
  for_each = var.roles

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
    resources = [for repo in each.value.ecr_repositories : var.ecr_repository_arns[repo]]
  }
}

resource "aws_iam_role_policy" "ecr_push" {
  for_each = var.roles

  name   = "ecr-push"
  role   = aws_iam_role.ecr_push[each.key].id
  policy = data.aws_iam_policy_document.ecr_push[each.key].json
}
