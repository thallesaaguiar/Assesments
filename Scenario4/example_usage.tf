# AWS Backup Module Usage Example

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

# Configure primary region provider (default alias)
provider "aws" {
  alias   = "primary"
  region  = "eu-west-1"
  profile = "prod-account"
}

# Configure secondary region provider (for cross-region copy)
provider "aws" {
  alias   = "secondary"
  region  = "us-east-1"
  profile = "prod-account"
}

# Example: Deploy backup infrastructure for Production environment
module "aws_backup_prod" {
  source = "./"

  # map the module's aws provider and its "secondary" alias to the
  # providers we configured above. the module expects `aws` (default)
  # and `aws.secondary`.
  providers = {
    aws            = aws.primary
    aws.secondary  = aws.secondary
  }

  aws_region             = "eu-west-1"
  environment            = "prod"

  # Backup schedule and retention
  backup_schedule            = "cron(0 2 ? * * *)"      # 2 AM UTC daily
  weekly_backup_schedule     = "cron(0 3 ? * SUN *)"    # 3 AM UTC Sunday
  backup_retention_days      = 30
  weekly_retention_days      = 90
  cold_storage_after_days    = 30

  # WORM Protection configuration
  min_retention_days    = 7
  max_retention_days    = 365

  # Cross-region configuration
  enable_cross_region_copy      = true
  secondary_region              = "us-east-1"
  cross_region_retention_days   = 90

  # Resource selection by tags
  recovery_point_tags = {
    BackupType = "automated"
    CostCenter = "infrastructure"
    Team       = "platform"
  }

  backup_owner_tag = "platform-team"

  # Reporting
  report_s3_bucket = "backup-reports-prod"
  report_regions   = ["eu-west-1", "us-east-1"]

  tags = {
    Environment = "prod"
    Managed     = "terraform"
  }

  # Cross‑account copy example (optional)
  enable_cross_account_copy        = true
  cross_account_destination_vault_arn = "arn:aws:backup:us-west-2:123456789012:vault:external-backup-vault"
  cross_account_backup_role_arn    = "arn:aws:iam::123456789012:role/BackupCopyRole"
  cross_account_retention_days     = 180
}

# Example outputs
output "primary_vault_arn" {
  value = module.aws_backup_prod.backup_vault_primary_arn
}

output "backup_plan_id" {
  value = module.aws_backup_prod.backup_plan_id
}
