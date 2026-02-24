# AWS Backup Module - Main Configuration

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

# NOTE: the aws provider(s) are not configured inside the module so that the
# caller can supply a default configuration and an optional aliased
# configuration (usually to operate in a second region or account).  See the
# top‑level README and the example in `usage_example.tf` for how to pass
# `aws` and `aws.secondary` via the `providers` argument of the module.

# Create KMS key for backup encryption (primary region)
resource "aws_kms_key" "backup_key" {
  description             = "KMS key for backup encryption in ${var.aws_region}"
  deletion_window_in_days = 10
  enable_key_rotation     = true

  tags = merge({
    Name        = "backup-encryption-key"
    Environment = var.environment
  }, var.tags)
}

resource "aws_kms_alias" "backup_key_alias" {
  name          = "alias/backup-${var.environment}"
  target_key_id = aws_kms_key.backup_key.key_id
}

# secondary KMS key (only when cross-region copy is activated)
resource "aws_kms_key" "backup_key_secondary" {
  count                   = var.enable_cross_region_copy ? 1 : 0
  provider                = aws.secondary
  description             = "KMS key for backup encryption in ${var.secondary_region}"
  deletion_window_in_days = 10
  enable_key_rotation     = true

  tags = merge({
    Name        = "backup-encryption-key"
    Environment = var.environment
  }, var.tags)
}

resource "aws_kms_alias" "backup_key_alias_secondary" {
  count          = var.enable_cross_region_copy ? 1 : 0
  provider       = aws.secondary
  name           = "alias/backup-${var.environment}"
  target_key_id  = aws_kms_key.backup_key_secondary[0].key_id
}

# IAM Role for AWS Backup service
resource "aws_iam_role" "backup_role" {
  name = "aws-backup-role-${var.environment}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "backup.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = merge({
    Environment = var.environment
  }, var.tags)
}

resource "aws_iam_role_policy_attachment" "backup_policy" {
  role       = aws_iam_role.backup_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "backup_restore_policy" {
  role       = aws_iam_role.backup_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}

# Backup Vault with encryption and WORM protection (primary)
resource "aws_backup_vault" "primary" {
  name          = "backup-vault-${var.environment}-primary"
  kms_key_arn   = aws_kms_key.backup_key.arn
  force_destroy = false

  tags = merge({
    Environment = var.environment
    Region      = var.aws_region
  }, var.tags)
}

# Secondary vault for cross-region replication
resource "aws_backup_vault" "secondary" {
  count                   = var.enable_cross_region_copy ? 1 : 0
  name                    = "backup-vault-${var.environment}-secondary"
  kms_key_arn             = aws_kms_key.backup_key_secondary[0].arn
  force_destroy           = false

  provider = aws.secondary

  tags = merge({
    Environment = var.environment
    Region      = var.secondary_region
  }, var.tags)
}

# Backup Vault Lock for WORM protection (primary)
resource "aws_backup_vault_lock_configuration" "primary_lock" {
  backup_vault_name       = aws_backup_vault.primary.name
  min_retention_days      = var.min_retention_days
  max_retention_days      = var.max_retention_days
  changeable_for_days     = 3
}

# Vault Lock for secondary (cross-region)
resource "aws_backup_vault_lock_configuration" "secondary_lock" {
  count                   = var.enable_cross_region_copy ? 1 : 0
  backup_vault_name       = aws_backup_vault.secondary[0].name
  min_retention_days      = var.min_retention_days
  max_retention_days      = var.max_retention_days
  changeable_for_days     = 3

  provider = aws.secondary
}

# Backup Plan
resource "aws_backup_plan" "backup_plan" {
  name = "backup-plan-${var.environment}"

  rule {
    rule_name                  = "daily_backup"
    target_vault_name          = aws_backup_vault.primary.name
    schedule                   = var.backup_schedule
    start_window               = 60
    completion_window          = 120
    enable_continuous_backup   = var.enable_continuous_backup
    recovery_point_tags        = var.recovery_point_tags

    lifecycle {
      delete_after       = var.backup_retention_days
      cold_storage_after = var.cold_storage_after_days
    }

    # Cross-region copy configuration
    dynamic "copy_action" {
      for_each = var.enable_cross_region_copy ? [1] : []

      content {
        destination_vault_arn = aws_backup_vault.secondary[0].arn

        lifecycle {
          delete_after = var.cross_region_retention_days
        }
      }
    }

    # Optional cross-account copy (requires destination vault ARN with proper permissions)
    dynamic "copy_action" {
      for_each = var.enable_cross_account_copy && var.cross_account_destination_vault_arn != "" ? [1] : []

      content {
        destination_vault_arn = var.cross_account_destination_vault_arn

        lifecycle {
          delete_after = var.cross_account_retention_days
        }
      }
    }
  }

  # Weekly backup rule with cross-account copy
  rule {
    rule_name                  = "weekly_backup"
    target_vault_name          = aws_backup_vault.primary.name
    schedule                   = var.weekly_backup_schedule
    start_window               = 60
    completion_window          = 180
    enable_continuous_backup   = false
    recovery_point_tags        = var.recovery_point_tags

    lifecycle {
      delete_after = var.weekly_retention_days
    }
  }

  tags = merge({
    Name        = "backup-plan-${var.environment}"
    Environment = var.environment
  }, var.tags)
}

# Backup Selection - Resources with specific tags
resource "aws_backup_selection" "resources_by_tag" {
  name            = "backup-selection-${var.environment}"
  plan_id         = aws_backup_plan.backup_plan.id
  iam_role_arn    = aws_iam_role.backup_role.arn

  selection_tag {
    key      = "ToBackup"
    value    = "true"
    type     = "STRINGEQUALS"
  }

  selection_tag {
    key      = "Environment"
    value    = var.environment
    type     = "STRINGEQUALS"
  }

  dynamic "selection_tag" {
    for_each = var.backup_owner_tag != null ? [1] : []

    content {
      key      = "Owner"
      value    = var.backup_owner_tag
      type     = "STRINGEQUALS"
    }
  }

  resources = var.specific_resource_arns
}

# AWS Backup report configuration
resource "aws_backup_report_plan" "backup_report" {
  name = "backup-report-${var.environment}"

  report_setting {
    report_template = "BACKUP_JOB_REPORT"
    accounts        = [data.aws_caller_identity.current.account_id]
    regions         = var.report_regions
  }

  report_delivery_channel {
    s3_bucket_name = var.report_s3_bucket
    formats        = ["JSON", "CSV"]
  }

  tags = merge({
    Environment = var.environment
  }, var.tags)
}

data "aws_caller_identity" "current" {}
