# Output definitions for AWS Backup Module

output "backup_vault_primary_arn" {
  value       = aws_backup_vault.primary.arn
  description = "ARN of the primary backup vault"
}

output "backup_vault_primary_name" {
  value       = aws_backup_vault.primary.name
  description = "Name of the primary backup vault"
}

output "backup_vault_secondary_arn" {
  value       = try(aws_backup_vault.secondary[0].arn, null)
  description = "ARN of the secondary backup vault (cross-region)"
}

output "backup_plan_id" {
  value       = aws_backup_plan.backup_plan.id
  description = "ID of the AWS Backup Plan"
}

output "backup_plan_arn" {
  value       = aws_backup_plan.backup_plan.arn
  description = "ARN of the AWS Backup Plan"
}

output "backup_selection_id" {
  value       = aws_backup_selection.resources_by_tag.id
  description = "ID of the backup selection"
}

output "backup_role_arn" {
  value       = aws_iam_role.backup_role.arn
  description = "ARN of the IAM role for AWS Backup"
}

output "kms_key_id" {
  value       = aws_kms_key.backup_key.id
  description = "ID of the KMS key used for backup encryption"
}

output "kms_key_arn" {
  value       = aws_kms_key.backup_key.arn
  description = "ARN of the KMS key used for backup encryption (primary region)"
}

output "kms_key_secondary_arn" {
  value       = try(aws_kms_key.backup_key_secondary[0].arn, null)
  description = "ARN of the KMS key created in the secondary region (if cross-region copy is enabled)"
}

output "backup_report_plan_arn" {
  value       = aws_backup_report_plan.backup_report.arn
  description = "ARN of the backup report plan"
}
