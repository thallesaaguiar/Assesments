# Variable definitions for AWS Backup Module

variable "aws_region" {
  type        = string
  description = "Primary AWS region for backup vault"
  default     = "eu-west-1"
}


variable "environment" {
  type        = string
  description = "Environment name (e.g., dev, prod, staging)"
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be dev, staging, or prod."
  }
}

variable "backup_schedule" {
  type        = string
  description = "Cron expression for daily backup schedule"
  default     = "cron(0 2 ? * * *)"  # 2 AM UTC daily
}

variable "weekly_backup_schedule" {
  type        = string
  description = "Cron expression for weekly backup schedule"
  default     = "cron(0 3 ? * SUN *)"  # 3 AM UTC Sunday
}

variable "backup_retention_days" {
  type        = number
  description = "Number of days to retain daily backups"
  default     = 30
}

variable "weekly_retention_days" {
  type        = number
  description = "Number of days to retain weekly backups"
  default     = 90
}

variable "cold_storage_after_days" {
  type        = number
  description = "Number of days after which to move backups to cold storage"
  default     = 30
}

variable "min_retention_days" {
  type        = number
  description = "Minimum retention days for WORM lock (vault lock)"
  default     = 7
}

variable "max_retention_days" {
  type        = number
  description = "Maximum retention days for WORM lock (vault lock)"
  default     = 365
}

variable "enable_continuous_backup" {
  type        = bool
  description = "Enable continuous backup for supported resources (like RDS, DynamoDB)"
  default     = false
}

variable "enable_cross_region_copy" {
  type        = bool
  description = "Enable cross-region replication of backups"
  default     = true
}

variable "secondary_region" {
  type        = string
  description = "Secondary AWS region for cross-region backup copy"
  default     = "us-east-1"
}

variable "cross_region_retention_days" {
  type        = number
  description = "Retention days for cross-region backup copies"
  default     = 90
}

variable "recovery_point_tags" {
  type        = map(string)
  description = "Tags to apply to recovery points"
  default = {
    BackupType = "automated"
    CostCenter = "infrastructure"
  }
}

variable "backup_owner_tag" {
  type        = string
  description = "Owner tag value for backup selection filtering (optional)"
  default     = null
}

variable "specific_resource_arns" {
  type        = list(string)
  description = "List of specific resource ARNs to include in backup (if not using tags)"
  default     = []
}

variable "report_s3_bucket" {
  type        = string
  description = "S3 bucket name for backup reports"
}

variable "report_regions" {
  type        = list(string)
  description = "List of regions to include in backup reports"
  default     = ["eu-west-1", "us-east-1"]
}

variable "cross_account_backup_role_arn" {
  type        = string
  description = "ARN of the cross-account IAM role that AWS Backup will assume in the secondary account (optional)"
  default     = null
  validation {
    condition     = var.cross_account_backup_role_arn == null || length(var.cross_account_backup_role_arn) > 0
    error_message = "cross_account_backup_role_arn, if specified, must be a non-empty string."
  }
}

variable "cross_account_destination_vault_arn" {
  type        = string
  description = "ARN of the backup vault in a different AWS account to copy recovery points to (optional)"
  default     = ""
  validation {
    condition     = length(var.cross_account_destination_vault_arn) >= 0
    error_message = "cross_account_destination_vault_arn must be a string (empty ok)."
  }
}

variable "enable_cross_account_copy" {
  type        = bool
  description = "Enable copying backups to a vault in another AWS account"
  default     = false
}

variable "cross_account_retention_days" {
  type        = number
  description = "Number of days to retain cross-account backup copies"
  default     = 90
}

variable "tags" {
  type        = map(string)
  description = "Additional tags to apply to created resources"
  default     = {}
}
