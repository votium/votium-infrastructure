output "kms_key_arn" {
  value = aws_kms_key.main.arn
}

output "kms_key_id" {
  value = aws_kms_key.main.key_id
}

output "kms_alias_name" {
  value = aws_kms_alias.main.name
}

output "nlb_security_group_id" {
  value = aws_security_group.nlb.id
}

output "app_security_group_id" {
  value = aws_security_group.app.id
}

output "rds_security_group_id" {
  value = aws_security_group.rds.id
}

output "bastion_security_group_id" {
  value = aws_security_group.bastion.id
}
