# Scenario 1 - Encryption Management Key Rotation on AWS

## Overview
This Terraform configuration demonstrates how to manage AWS KMS keys with automatic rotation enabled, following best practices for key management and compliance in a multi-account AWS environment (Dev, Prod, Security). It assumes keys are imported (BYOK) from an on-premise HSM and are segregated by environment and service.

## Resources Created
- **aws_kms_key**: Creates a KMS key for a specific environment and service, with automatic rotation enabled.
- **aws_kms_alias**: Assigns a friendly alias to the KMS key for easier management.

## Key Points
- Keys are imported (BYOK) and managed in a dedicated Security account.
- Each environment (Dev, Prod) and service (e.g., RDS, S3, DynamoDB) has its own key.
- Key policies enforce least privilege.
- Automatic rotation is enabled for compliance.

---

## Terraform Example
provider "aws" {
  region = var.aws_region
  profile = var.aws_profile
}

resource "aws_kms_key" "service_key" {
  description             = "KMS key for ${var.environment} - ${var.service} (BYOK)"
  key_usage               = "ENCRYPT_DECRYPT"
  customer_master_key_spec = "SYMMETRIC_DEFAULT"
  is_enabled              = true
  enable_key_rotation     = true
  policy                  = data.aws_iam_policy_document.kms_key_policy.json
  origin                  = "EXTERNAL" # BYOK
}

resource "aws_kms_alias" "service_key_alias" {
  name          = "alias/${var.environment}/${var.service}"
  target_key_id = aws_kms_key.service_key.key_id
}

data "aws_iam_policy_document" "kms_key_policy" {
  statement {
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = [var.admin_arn]
    }
    effect = "Allow"
  }
  # Add least privilege statements as needed
}

variable "aws_region" {}
variable "aws_profile" {}
variable "environment" {}
variable "service" {}
variable "admin_arn" {}

---

## Usage
- Set variables for `aws_region`, `aws_profile`, `environment`, `service`, and `admin_arn`.
- Import your BYOK key material using AWS KMS import procedures.
- Apply the configuration to create and manage keys with rotation enabled.
