locals {
  # Debe coincidir con la versión mayor de engine_version
  major_version = split(".", var.engine_version)[0]
}

module "db" {
  source  = "terraform-aws-modules/rds/aws"
  version = "~> 6.0"

  identifier = "${var.name}-postgres"

  engine               = "postgres"
  engine_version       = var.engine_version
  family               = "postgres${local.major_version}"
  major_engine_version = local.major_version
  instance_class       = var.instance_class

  # Almacenamiento
  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = "gp3"
  storage_encrypted     = true
  kms_key_id            = var.kms_key_arn

  # Base de datos y credenciales (Secrets Manager)
  db_name                             = var.db_name
  username                            = var.username
  port                                = 5432
  manage_master_user_password         = true
  master_user_secret_kms_key_id       = var.kms_key_arn
  iam_database_authentication_enabled = false

  # Red
  create_db_subnet_group = false
  db_subnet_group_name   = var.db_subnet_group_name
  vpc_security_group_ids = [var.security_group_id]
  publicly_accessible    = false

  # Alta disponibilidad
  multi_az = true

  # Backups y protección
  backup_retention_period    = var.backup_retention_period
  backup_window              = "07:00-08:00" # UTC
  maintenance_window         = "Sun:08:30-Sun:09:30"
  copy_tags_to_snapshot      = true
  deletion_protection        = true
  skip_final_snapshot        = false
  auto_minor_version_upgrade = true
  apply_immediately          = false

  # Observabilidad
  performance_insights_enabled          = true
  performance_insights_kms_key_id       = var.kms_key_arn
  performance_insights_retention_period = 7
  monitoring_interval                   = 60
  create_monitoring_role                = true
  monitoring_role_name                  = "${var.name}-rds-monitoring"
  monitoring_role_use_name_prefix       = false
  enabled_cloudwatch_logs_exports       = ["postgresql", "upgrade"]

  # Parameter group propio
  create_db_parameter_group = true
  parameter_group_name      = "${var.name}-postgres${local.major_version}"
  parameters = [
    {
      name         = "rds.force_ssl"
      value        = "1"
      apply_method = "pending-reboot"
    },
    {
      name  = "log_min_duration_statement"
      value = "1000" # ms: registra consultas lentas
    },
  ]

  # Postgres no usa option groups
  create_db_option_group = false
}
