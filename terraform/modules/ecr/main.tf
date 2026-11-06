locals {
  lifecycle_policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Expirar imagenes sin tag a los ${var.untagged_expire_days} dias"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = var.untagged_expire_days
        }
        action = { type = "expire" }
      },
      {
        rulePriority = 2
        description  = "Conservar las ultimas ${var.max_tagged_images} imagenes"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = var.max_tagged_images
        }
        action = { type = "expire" }
      },
    ]
  })
}

module "repo" {
  source  = "terraform-aws-modules/ecr/aws"
  version = "~> 3.0"

  for_each = toset(var.repositories)

  repository_name                 = each.value
  repository_image_tag_mutability = contains(var.mutable_repositories, each.value) ? "MUTABLE" : "IMMUTABLE"
  repository_image_scan_on_push   = true
  repository_force_delete         = false

  repository_encryption_type = var.kms_key_arn == null ? "AES256" : "KMS"
  repository_kms_key         = var.kms_key_arn

  # Sin policy de repositorio: el acceso se da por IAM (misma cuenta)
  create_repository_policy = false
  attach_repository_policy = false

  repository_lifecycle_policy = local.lifecycle_policy
}
