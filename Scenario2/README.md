# Scenario 2 - APIs-as-a-Product on AWS

As described in the assessment, all APIs are public by design and exposed
via a single DNS name `api.allianz-trade.com`. They are fronted by a
CloudFront distribution protected by a global WAFv2/Shield Advanced. The
backend consists of Lambda functions and Fargate services behind internal
ALBs. Different teams manage each API but the surface is unified.

## 1. Weaknesses in the current architecture
- **Single public endpoint for all APIs** increases blast radius. A
  compromised API could affect others.
- **No internal/external separation**. Internal traffic still traverses
  the public internet and CloudFront, adding latency and risk of
  egress charges.
- **WAF bypass risk**: any client that discovers the regional API Gateway
  endpoint can call it directly, circumventing the global WAF rules.
- **Lack of fine-grained routing**: with a single distribution the
  operational burden of mapping path to specific backend is manual.
- **Scaling & operational overhead**: all traffic goes through CloudFront
  even when not needed, which may raise costs and complexity.

## 2. Suggested new architecture (internal vs external traffic)
1. **Private APIs for internal-only services.** Use API Gateway with
   `PRIVATE` endpoint type and expose it via VPC Interface Endpoints
   (AWS PrivateLink). Internal clients route directly through the VPC
   endpoint, avoiding the public internet and CloudFront.
2. **Dual‑visibility APIs (internal & external).** Continue to deploy a
   regional public API Gateway, but front it with CloudFront for
   external traffic and route internal traffic via the VPC endpoint.
3. **DNS split-horizon**: use Route 53 private hosted zone for the
   internal view of `api.allianz-trade.com` pointing at the VPC endpoint
   network interface(s); public hosted zone points at the CloudFront
   distribution.
4. **Local network peering/direct connect**: internal clients, whether on
   premises or in another VPC, can resolve and hit the API without
   traversing the internet.
5. **Minimal impact rollout**: enable Private APIs alongside existing
   public APIs. Gradually update client configurations to use the private
   DNS name. No change required for existing external callers.

Diagram (simplified):
![API architecture diagram](Scenario2-Diagram.png)

(Private DNS zone ensures the same FQDN resolves differently.)

## 3. CloudFront path‑based routing to multiple API Gateways
CloudFront supports multiple origins and `ordered_cache_behavior` entries
where you specify `path_pattern` and `target_origin_id`:

```hcl
# example cache behaviour rule
ordered_cache_behavior {
  path_pattern     = "/us/*"
  target_origin_id = "apigw-us-east-1"
  # ... other settings ...
}
```

In the Terraform example `api_architecture.tf`, two origins were defined
(`apigw-eu-west-1` and `apigw-us-east-1`), and the second behavior routes
`/us/*` requests to the US gateway while the default route goes to the EU
gateway. You can extend this pattern for every team’s API or for versioned
APIs.

Alternatively, you can use CloudFront Functions or Lambda@Edge to
inspect the incoming request path and rewrite the `Origin` header on the
fly, but ordered behaviors are simpler and cheaper.

## 4. Protecting regional API Gateway endpoints from bypass
- **Use resource policies on the API Gateway** to only allow requests
  coming from CloudFront or from your VPC endpoints. Example policy snippet:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowCloudFrontOnly",
      "Effect": "Deny",
      "Principal": "*",
      "Action": "execute-api:Invoke",
      "Resource": "arn:aws:execute-api:us-east-1:123456789012:*/
*/*",
      "Condition": {
        "StringNotEquals": {
          "aws:SourceVpce": "vpce-0123456789abcdef0",
          "aws:SourceIp": "203.0.113.0/24"
        }
      }
    }
  ]
}
```

The `aws:SourceVpce` condition lets only traffic from the VPC endpoint
  (used by internal clients) or specified IP ranges (CloudFront edge
  locations) reach the API. CloudFront adds its `aws:SourceIp` header.
- **Enable AWS WAF at the API Gateway stage** and use the `AWSManagedRules`.
- **TLS mutual authentication** can be enforced for internal clients if
  needed, via mutual TLS on the API Gateway.
- **Private DNS + IP whitelisting** ensures that the published IPs of the
  regional endpoint are not accessible from outside the network.

## Terraform snippets and resources
The file `api_architecture.tf` in this folder contains examples for:
- Creating a CloudFront distribution with two API Gateway origins and
  path-based routing (`ordered_cache_behavior`).
- Configuration of a private API Gateway (`endpoint_configuration` with
  VPC endpoint).
- Sample variables you would supply for region, VPC, etc.

By adapting those snippets to your account structure you can implement
both the public+private routing strategy and enforce WAF/Shield on the
CloudFront layer.

---

## References & further reading
- [API Gateway PrivateEndpoints and VPC Endpoint Integration](https://docs.aws.amazon.com/apigateway/latest/developerguide/apigateway-private-apis.html)
- [CloudFront Path-based Routing](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/distribution-web-values-specify.html#DownloadDistValuesPathPattern)
- [API Gateway Resource Policies](https://docs.aws.amazon.com/apigateway/latest/developerguide/apigateway-resource-policies.html)
- [AWS WAF Integration with CloudFront and API Gateway](https://docs.aws.amazon.com/waf/latest/developerguide/waf-chapter.html)
