# assessmentsAWS

This repository contains a collection of Terraform/architecture exercises
used for skills validation at Allianz Trade. Each `Scenario*` folder is a
self‑contained case study illustrating a common cloud challenge and a
proposed solution.

---

## Available Scenarios

### [Scenario1](Scenario1/)
**Encryption Management & Key Rotation on AWS**

Investigation of the operational and security impacts of rotating KMS
customer‑managed keys, plus a Terraform example (`kms_key_rotation.tf`)
that enables rotation and a corresponding AWS Config rule. The
accompanying README covers inventory, BYOK import, policy updates, and
monitoring non‑compliant resources.

### [Scenario2](Scenario2/)
**APIs‑as‑a‑Product architecture**

Design patterns for hosting multiple public APIs under a single DNS name
with CloudFront, WAF/Shield, Lambda/Fargate backends and API Gateway.
Explores risks of a shared endpoint, introduces private (internal) APIs
via VPC endpoints, and provides Terraform snippets (`api_architecture.tf`)
for path‑based routing and resource policies.

### [Scenario4](Scenario4/)
**AWS Backup module & policy**

Terraform module implementing a comprehensive AWS Backup strategy:
- daily/weekly plans with encryption & cold storage
- cross‑region and optional cross‑account copies
- WORM vault locks, KMS keys per region
- tag‑based resource selection and reporting

Documentation, variables, and examples are included; see
the `Scenario4/README.md` for full details and an external usage
example (`usage_example.tf` at the repo root).

---
