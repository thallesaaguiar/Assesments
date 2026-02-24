# Scenario 4 - AWS Backup Module

## Overview

This Terraform module implements a comprehensive AWS Backup solution for production environments with support for:
- **Automated backup plans** with daily and weekly schedules
- **Cross-region replication** for disaster recovery
- **WORM (Write Once Read Many) protection** via Vault Locks
- **Encryption** using customer-managed KMS keys
- **Tag-based resource selection** for flexible backup policies
- **Continuous backup** for supported services (RDS, DynamoDB, EBS)
- **Backup reporting** via S3

---

## 🛠️ Usage

Below is a minimal example of how to consume the module from a
root configuration.  the providers are aliased so that the module can
operate in two regions (or two accounts) at once; the second provider is
only required when `enable_cross_region_copy` is set to `true`.

```hcl
provider "aws" {
  alias   = "primary"
  region  = "eu-west-1"
  profile = "prod-account"
}

provider "aws" {
  alias   = "secondary"
  region  = "us-east-1"
  profile = "prod-account"
}

module "aws_backup_prod" {
  source = "./Scenario4"

  providers = {
    aws           = aws.primary
    aws.secondary = aws.secondary
  }

  aws_region            = "eu-west-1"
  environment           = "prod"

  report_s3_bucket      = "backup-reports-prod"
  report_regions        = ["eu-west-1", "us-east-1"]

  tags = {
    Managed = "terraform"
    Team    = "platform"
  }

  enable_cross_account_copy          = true
  cross_account_destination_vault_arn = "arn:aws:backup:us-west-2:123456789012:vault/remote"
  cross_account_backup_role_arn      = "arn:aws:iam::123456789012:role/BackupCopyRole"
  cross_account_retention_days       = 180
}
```

---

## 📊 Technical Details & Requirements

The implementation follows a **four-pillar approach** to ensure comprehensive backup governance, addressing all requirements from the assessment:

---

### 1️⃣ **Plan Definition** ✅
Defines backup frequency, retention, encryption strategy and tags

> **Note:** all resources created by the module automatically merge the
> contents of the `var.tags` map with a couple of required identifiers
> (Environment, Region, Name etc.). Pass a custom `tags` block when you
> want to add cloud‑owner, cost centre or other metadata across the
> entire backup stack.

| Aspect | Configuration |
|--------|---------------|
| **Backup Frequency** | Daily `cron(0 2 ? * * *)` (2 AM UTC) + Weekly `cron(0 3 ? * SUN *)` (Sundays 3 AM) |
| **Daily Retention** | 30 days (then cold storage) |
| **Weekly Retention** | 90 days |
| **Cold Storage** | Automatic transition after 30 days (~70% cost savings) |
| **Encryption Algorithm** | AES-256 (AWS KMS managed) |
| **Encryption Key** | Customer-managed KMS key with **annual auto-rotation** |
| **Key Scope** | Separate key per region (eu-west-1, us-east-1) |

**Terraform Implementation:**
```hcl
rule {
  rule_name                  = "daily_backup"
  target_backup_vault_name   = aws_backup_vault.primary.name
  schedule                   = "cron(0 2 ? * * *)"
  start_window               = 60              # Backup window: 60 min
  completion_window          = 120             # Complete within 120 min
  enable_continuous_backup   = true            # Point-in-time recovery
  
  lifecycle {
    delete_after            = 30               # Delete after 30 days
    cold_storage_after      = 30               # Move to cold store after 30d
  }
}
```

---

### 2️⃣ **Resource Selection** ✅
Automatic selection via tag-based discovery

**All Supported Resource Types:**
- ✅ EC2 instances, EBS volumes
- ✅ RDS (MySQL, PostgreSQL, Aurora, Oracle, SQL Server)
- ✅ DynamoDB tables
- ✅ EFS, FSx (Windows/Lustre/OpenZFS/NetApp), ElastiCache
- ✅ S3, Redshift, Storage Gateway
- ✅ VMware vSphere (on-premises integration)

**Tag-Based Selection Mechanism:**
```hcl
resource "aws_backup_selection" "resources_by_tag" {
  selection_tag {
    key      = "ToBackup"         # Primary: marks backup-eligible resources
    value    = "true"
    type     = "STRINGEQUALS"
  }
  
  selection_tag {
    key      = "Environment"      # Segregate by environment: prod/staging/dev
    value    = "prod"
    type     = "STRINGEQUALS"
  }
  
  selection_tag {
    key      = "Owner"            # Optional: track team ownership
    value    = var.backup_owner_tag
    type     = "STRINGEQUALS"
  }
}
```

**Strategy:**
- Resources matching **ALL tags** are automatically enrolled
- New resources tagged during creation are immediately included in backup plan
- No manual resource registration needed

---

### 3️⃣ **X-Region/X-Account Copy** ✅
Disaster recovery via cross-region and cross-account replication

> **Variables:**
> * `enable_cross_region_copy` – boolean toggle (default `true`)
> * `enable_cross_account_copy` – boolean toggle for an external account
> * `cross_account_destination_vault_arn` – target vault in other account
> * `cross_account_backup_role_arn` – IAM role that Backup service will
>   assume in the destination account (required for cross‑account)
> * `cross_region_retention_days`, `cross_account_retention_days` –
>   configurable retention periods for each copy.

**Cross-Region Configuration:**

| Parameter | Value | Purpose |
|-----------|-------|---------|
| **Primary Region** | `eu-west-1` (Ireland) | Main backup location |
| **Secondary Region** | `us-east-1` (N. Virginia) | DR replica location |
| **Copy Frequency** | Daily (immediate) | Automatic at recovery point creation |
| **Secondary Retention** | 90 days | Longer retention for archive |
| **Encryption** | KMS cross-region policy | Secondary vault encrypted with same key policy |
| **Copy-on-Create** | Yes | Async copy initiated on backup completion |

**Terraform Implementation:**
```hcl
copy_action {
  destination_vault_arn = aws_backup_vault.secondary[0].arn
  
  lifecycle {
    delete_after        = 90    # Retention in secondary region (90d)
    cold_storage_after  = 30    # Cold storage after 30d in secondary
  }
}
```

**Cross-Account Backup (Optional):**
- **Use Case:** Backup production account from dedicated backup account
- **Mechanism:** IAM role assumption via `cross_account_backup_role_arn`
- **Authentication:** Cross-account role with AssumeRole permissions
- **Encryption:** Secondary region key policy allows cross-account key access

**Supported for Cross-Region Copy:**
- ✅ EBS volumes
- ✅ RDS databases & Aurora
- ✅ DynamoDB (with PITR enabled)
- ✅ S3 (with explicit copy actions)

---

### 4️⃣ **WORM Protection** ✅
Write-Once-Read-Many (immutable backups) to prevent ransomware and ensure compliance

**Vault Lock Configuration:**
```hcl
resource "aws_backup_vault_lock_configuration" "primary_lock" {
  backup_vault_name   = aws_backup_vault.primary.name
  min_retention_days  = 7         # Minimum retention: 7 days (enforced)
  max_retention_days  = 365       # Maximum retention: 1 year (enforced)
  changeable_for_days = 3         # Grace period: 3 days to unlock changes
}
```

**Protection Guarantees:**

| Feature | Benefit | Compliance Use Case |
|---------|---------|---------------------|
| **Min Retention (7 days)** | Prevents immediate deletion of backups | GDPR: minimum retention for recovery |
| **Max Retention (365 days)** | Data cannot be kept indefinitely | HIPAA/PCI-DSS: enforced purge schedule |
| **3-Day Unlock Grace Period** | Requires deliberation before changes | Regulatory: audit trail of unlock intent |
| **Immutable Lock Status** | Admin users cannot bypass locks | Ransomware: prevents backup deletion |
| **Audit Trail** | All lock changes logged in CloudTrail | Compliance: tamper-proof evidence |

**Unlock Process (if needed):**
1. Initiate unlock request via AWS CLI/API (console disabled)
2. 3-day confirmation window starts (changes cannot be made)
3. After 3 days, lock can be disabled
4. Vault lock remains locked until explicitly disabled
5. Only cross-account admins or root account can unlock

**WORM Benefits:**
✅ **Ransomware Protection**: Recovery points cannot be deleted (immutable)
✅ **Regulatory Compliance**: GDPR (right to be forgotten exemption), HIPAA retention, PCI-DSS
✅ **Operational Safety**: Accidental admin deletions prevented
✅ **Auditability**: All unlock attempts logged with timestamps

---

## Architecture Overview

The solution implements a multi-layered backup strategy:
![Diagram](images/Scenario4-Diagram.png)
<!-- ```
┌─────────────────────────────────────────────────────┐
│           PRODUCTION ACCOUNT (PROD)                 │
├─────────────────────────────────────────────────────┤
│                                                     │
│  ┌──────────────────────────────────────────────┐  │
│  │ Backup Plan                                  │  │
│  ├──────────────────────────────────────────────┤  │
│  │ • Daily backup: cron(0 2 ? * * *)           │  │
│  │ • Weekly backup: cron(0 3 ? * SUN *)        │  │
│  │ • Continuous backup (RDS, DynamoDB)         │  │
│  └──────────────────────────────────────────────┘  │
│                         │                          │
│         ┌───────────────┼───────────────┐          │
│         │               │               │          │
│    ┌────▼─────┐   ┌────▼─────┐   ┌────▼──────┐   │
│    │  Primary  │   │ Resource  │   │  Tagging  │   │
│    │  Vault    │   │ Selection │   │  Strategy │   │
│    │ (WORM on) │   │ (by tags) │   │  ToBackup │   │
│    └────┬─────┘   └──────────┘   │  Owner    │   │
│         │                         │  Env      │   │
│         │                         └───────────┘   │
│         │ CROSS-REGION COPY                       │
│         │ (Daily/Weekly to secondary)             │
│         │                                         │
│         └─────────────────────┬───────────────────┤
│                               │                   │
│                          ┌────▼─────┐             │
│                          │Secondary  │             │
│                          │Vault      │             │
│                          │(us-east-1)│             │
│                          │(WORM on)  │             │
│                          └──────────┘             │
│                                                     │
│  ┌──────────────────────────────────────────────┐  │
│  │   KMS Encryption                            │  │
│  │   • Key rotation enabled                    │  │
│  │   • Separate key for each region            │  │
│  └──────────────────────────────────────────────┘  │
│                                                     │
│  ┌──────────────────────────────────────────────┐  │
│  │   Backup Reports → S3                        │  │
│  │   • JSON & CSV formats                      │  │
│  │   • Multi-region visibility                 │  │
│  └──────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────┘
``` -->

## Requirements Met

### 1. **Plan Definition** ✅
- **Daily backups** at 2 AM UTC via cron schedule
- **Weekly backups** at 3 AM UTC on Sundays
- **Flexible retention policies**: 30 days (daily), 90 days (weekly)
- **Cold storage transition** after 30 days to reduce costs
- **Backup window**: 60-120 seconds start/completion window

```hcl
rule {
  rule_name                  = "daily_backup"
  target_backup_vault_name   = aws_backup_vault.primary.name
  schedule                   = "cron(0 2 ? * * *)"
  lifecycle {
    delete_after       = 30
    cold_storage_after = 30
  }
}
```

### 2. **Resource Selection** ✅
Tag-based selection ensures automatic inclusion of resources:

```hcl
resource "aws_backup_selection" "resources_by_tag" {
  selection_tag {
    key      = "ToBackup"
    value    = "true"
    type     = "STRINGEQUALS"
  }
  selection_tag {
    key      = "Environment"
    value    = "prod"
    type     = "STRINGEQUALS"
  }
  selection_tag {
    key      = "Owner"
    value    = var.backup_owner_tag
    type     = "STRINGEQUALS"
  }
}
```

**Supported resource types:**
- EC2 instances
- EBS volumes
- RDS databases
- DynamoDB tables
- EFS file systems
- S3 (via cross-account AWS Backup)
- FSx for Windows/Lustre
- Aurora

### 3. **Cross-Region & Cross-Account Copy** ✅

**Cross-Region Copy Configuration:**
```hcl
copy_action {
  destination_vault_arn = aws_backup_vault.secondary[0].arn
  lifecycle {
    delete_after = 90  # 90-day retention in secondary region
  }
}
```

- Automatically copies daily backups to secondary region (US-East-1)
- Maintains 90-day retention in secondary vault
- Enables disaster recovery across regions
- For cross-account backups, use the `cross_account_backup_role_arn` variable to assume a role in the backup account

### 4. **WORM Protection (Vault Locks)** ✅

Implements immutable backups to prevent accidental deletion:

resource "aws_backup_vault_lock_configuration" "primary_lock" {
  backup_vault_name       = aws_backup_vault.primary.name
  min_retention_days      = 7      # Minimum retention enforced
  max_retention_days      = 365    # Maximum before cold storage/deletion
  changeable_for_days     = 3      # 3-day grace period to unlock
}

**WORM Benefits:**
- Prevents ransomware attacks via backup deletion
- Ensures compliance with regulatory retention requirements
- Locks configuration for defined retention periods
- Can only be unlocked after 3-day waiting period

### 5. **Encryption** ✅

Uses customer-managed KMS keys (BYOK equivalent):

resource "aws_kms_key" "backup_key" {
  description         = "KMS key for backup encryption"
  enable_key_rotation = true  # Annual key rotation
}

resource "aws_backup_vault" "primary" {
  name        = "backup-vault-prod-primary"
  kms_key_arn = aws_kms_key.backup_key.arn
}

- Keys are unique per region
- Automatic annual rotation enabled
- All recovery points encrypted at rest
- Encryption key access is logged via CloudTrail

### 6. **Continuous Backup** ✅

For supported services (RDS, DynamoDB):

```hcl
rule {
  enable_continuous_backup = true  # Point-in-time recovery
}
```

- Provides point-in-time recovery capability
- Recoverable to any second within retention window
- Supported on RDS and DynamoDB

### 7. **Backup Reporting** ✅

Automated reporting to S3 with multi-format support:


```hcl
resource "aws_backup_report_plan" "backup_report" {
  report_setting {
    report_template = "BACKUP_JOB_REPORT"
    s3_bucket_name  = "backup-reports-prod"
    formats         = ["JSON", "CSV"]
    regions         = ["eu-west-1", "us-east-1"]
  }
}
```

Tracks:
- Backup job completion status
- Recovery points created
- Compliance violations
- Storage utilization

---

## Module Components

### **main.tf**
- KMS key creation with auto-rotation
- IAM role and policies for AWS Backup service
- Primary and secondary backup vaults
- Vault locks for WORM protection
- Backup plan with multiple rules
- Resource selection by tags
- Backup report configuration

### **variables.tf**
- 15+ configurable parameters
- Defaults suitable for production
- Validation rules (e.g., environment must be dev/staging/prod)

### **outputs.tf**
- Vault ARNs and names
- Plan ID and ARN
- KMS key information
- Report plan ARN

### **usage_example.tf** (at repository root)
- Complete module instantiation example
- Multi-provider configuration
- Production-ready parameter values

---

## Usage

### Prerequisites
# Ensure S3 bucket exists for reports

```bash
aws s3api create-bucket \
  --bucket backup-reports-prod \
  --region eu-west-1 \
  --create-bucket-configuration LocationConstraint=eu-west-1
```

### Deployment

1. **Create terraform.tfvars:**

```hcl
aws_region  = "eu-west-1"
environment = "prod"

backup_schedule        = "cron(0 2 ? * * *)"
weekly_backup_schedule = "cron(0 3 ? * SUN *)"
backup_retention_days  = 30
weekly_retention_days  = 90

enable_cross_region_copy    = true
secondary_region            = "us-east-1"
cross_region_retention_days = 90

backup_owner_tag = "platform-team"
report_s3_bucket = "backup-reports-prod"
```

2. **Deploy:**
terraform init
terraform plan
terraform apply

3. **Tag resources for backup:**
# Example: Tag an EC2 instance

```bash
aws ec2 create-tags \
  --resources i-1234567890abcdef0 \
  --tags Key=ToBackup,Value=true Key=Environment,Value=prod Key=Owner,Value=platform-team
```

---

## Tagging Strategy

Resources are automatically selected for backup based on tags:

| Tag Key | Example Value | Required |
|---------|---------------|----------|
| ToBackup | true | Yes |
| Environment | prod | Yes |
| Owner | platform-team | Optional |

Example CloudFormation/Terraform resource:
```hcl
resource "aws_instance" "production_app" {
  tags = {
    ToBackup    = "true"
    Environment = "prod"
    Owner       = "platform-team"
    Name        = "prod-web-server-01"
  }
}
```

---

## Security & Compliance

✅ **WORM Protection**: Vaults locked; changes require 3-day approval period
✅ **Encryption**: KMS keys with annual rotation
✅ **Access Control**: Least privilege IAM role for backup service
✅ **Audit Logging**: All backup operations logged via CloudTrail
✅ **Multi-region**: Disaster recovery via cross-region vaults
✅ **Retention**: Enforced min/max retention via vault locks

---

## Cost Optimization

- **Cold Storage**: Backups transition to cold storage after 30 days (~70% savings)
- **Cross-Region Copy**: Only replicates necessary data
- **Lifecycle Rules**: Automatic deletion after 90 days for weekly, 30 days for daily
- **On-Demand**: Pay-per-backup pricing with no minimum commitments

---

## References

- [AWS Backup User Guide](https://docs.aws.amazon.com/aws-backup/latest/devguide/whatisbackup.html)
- [Backup Vault Locks (WORM)](https://docs.aws.amazon.com/aws-backup/latest/devguide/vault-lock.html)
- [Cross-Region Backup](https://docs.aws.amazon.com/aws-backup/latest/devguide/cross-region-backup.html)
- [AWS Backup with KMS Encryption](https://docs.aws.amazon.com/aws-backup/latest/devguide/encryption.html)
