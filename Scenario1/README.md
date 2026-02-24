# Scenario 1 - Encryption Management Key Rotation on AWS

## 1. Main Challenges and Impacts of Key Rotation
- **Downtime or Service Disruption**: Some services may require re-encryption or key re-association, potentially causing downtime.
- **Compatibility**: Not all AWS services support automatic key rotation or BYOK; custom solutions may be needed.
- **Access Management**: Ensuring all principals and services have access to the new key version.
- **Audit and Compliance**: Tracking which resources use which keys and ensuring all are rotated.
- **Data Re-encryption**: For some resources, data may need to be re-encrypted with the new key version.
- **Cost and Complexity**: Managing multiple keys, aliases, and policies increases operational overhead.
  - *Example:* a consistent alias naming scheme such as `alias/dev/rds` or `alias/prod/s3` helps automation tools locate the right key.

## 2. High-Level Steps for Applying Key Rotation
1. **Inventory** all KMS keys and associated resources (RDS, S3, DynamoDB, etc.).
   - Use `aws kms list-keys --profile security` and then `aws kms describe-key` to gather aliases and metadata.
2. **Enable automatic rotation** for eligible keys in AWS KMS.
   ```bash
   aws kms enable-key-rotation --key-id <key-id>
   ```
   In Terraform: `enable_key_rotation = true` (see `kms_key_rotation.tf`).
   
   **Terraform snippet for Config rule**:
   ```hcl
   resource "aws_config_config_rule" "kms_rotation" {
     name = "kms-key-rotation-enabled"

     source {
       owner             = "AWS"
       source_identifier = "KMS_KEY_ROTATION_ENABLED"
     }
   }
   ```
3. **For BYOK**: Re-import new key material as per AWS KMS BYOK process.
   - Generate a wrapping key and request import token:
     ```bash
     aws kms get-parameters-for-import --key-id <key-id> --wrapping-algorithm RSAES_OAEP_SHA_256 --wrapping-key-spec RSA_2048
     ```
   - Encrypt your key material with the returned public key and import.
4. **Update key policies** to ensure least privilege and correct access.
   - Example statement granting an EC2 instance role use of the key:
     ```json
     {
       "Sid": "AllowUseFromEC2",
       "Effect": "Allow",
       "Principal": {"AWS": "arn:aws:iam::111122223333:role/EC2AppRole"},
       "Action": ["kms:Encrypt", "kms:Decrypt", "kms:GenerateDataKey*"],
       "Resource": "*",
       "Condition": {
         "StringEquals": {"kms:ViaService": "ec2.us-east-1.amazonaws.com"}
       }
     }
     ```
   - Another snippet for an IAM user with read-only access:
     ```json
     {
       "Sid": "AllowReadOnly",
       "Effect": "Allow",
       "Principal": {"AWS": "arn:aws:iam::111122223333:user/KeyViewer"},
       "Action": ["kms:DescribeKey", "kms:GetKeyPolicy"],
       "Resource": "*"
     }
     ```
5. **Test** that all services can access and use the rotated keys.
   - Perform a sample `aws kms encrypt`/`decrypt` operation from each account.
6. **Monitor** for any failures or non-compliant resources.
7. **Document** the rotation process and update runbooks.

## 3. Monitoring Non-Compliant Resources (AWS Managed Services)
- **AWS Config**: Use AWS Config rules to check if KMS keys have rotation enabled and to identify resources (RDS, S3, DynamoDB) not using compliant keys.
  ```json
  {
    "ConfigRuleName": "kms-key-rotation-enabled",
    "Source": {
      "Owner": "AWS",
      "SourceIdentifier": "KMS_KEY_ROTATION_ENABLED"
    }
  }
  ```
  You can also create a custom rule that inspects resource encryption settings and compares the key alias.
- **AWS Security Hub**: Aggregates findings from AWS Config and other services for centralized monitoring. For example, enable the `KMS_ROTATION_ENABLED` insight.
- **CloudWatch Alarms**: Set up alarms for key usage anomalies or failed encryption operations; e.g., an alarm on `kms:Encrypt` metric if error rate spikes.
- **AWS Lambda**: Automate remediation or notifications for non-compliant resources. A Lambda function triggered by Config changes can tag or send SNS alerts.

## 4. Securing Key Material During Transportation (HSM to AWS KMS)
- **Use AWS KMS BYOK Import Procedures**: AWS provides a secure import mechanism using a wrapping key and import token, ensuring key material is encrypted in transit. The steps are:
  1. Call `aws kms get-parameters-for-import` to obtain a public key and import token.
  2. Encrypt your on‑premise key material with the public key using RSAES_OAEP_SHA_256.
  3. Call `aws kms import-key-material` with the encrypted blob and import token.
  4. Sample AWS CLI import:
     ```bash
     aws kms import-key-material \
       --key-id <key-id> \
       --encrypted-key-material fileb://wrapped-key.bin \
       --import-token fileb://import-token.bin \
       --expiration-model KEY_MATERIAL_EXPIRES \
       --valid-to 2026-12-31T23:59:59
     ```
- **TLS/SSL**: Always use secure, encrypted channels for any communication. The KMS CLI uses HTTPS by default.
- **Physical Security**: Ensure HSM and key export processes are physically secure and access-controlled; handle key material in tamper-proof hardware modules.
- **Audit and Logging**: Log all key export/import operations for traceability via CloudTrail; look for `ImportKeyMaterial` events.

---

## References
- [AWS KMS BYOK Documentation](https://docs.aws.amazon.com/kms/latest/developerguide/importing-keys.html)
- [AWS Config Rules for KMS](https://docs.aws.amazon.com/config/latest/developerguide/kms-cmk-not-scheduled-for-deletion.html)
- [AWS Security Hub](https://aws.amazon.com/security-hub/)
