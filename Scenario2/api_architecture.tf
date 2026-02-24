# Scenario2 - APIs as a Product (Terraform examples)

# This file contains a few illustrative resources to show how the
# architecture described in Scenario2 could be implemented in Terraform.
# It is not a complete deployable configuration, but it does highlight
# the key points discussed in the README.

provider "aws" {
  region  = var.aws_region
  profile = var.aws_profile
}

# Example: CloudFront distribution with multiple origin behaviors path-based
resource "aws_cloudfront_distribution" "api_global" {
  enabled = true
  comment = "Global API distribution, routes to multiple API Gateways"

  origin {
    origin_id   = "apigw-eu-west-1"
    domain_name = var.apigw_eu_domain

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  origin {
    origin_id   = "apigw-us-east-1"
    domain_name = var.apigw_us_domain

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  default_cache_behavior {
    allowed_methods  = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods   = ["GET", "HEAD"]
    target_origin_id = "apigw-eu-west-1"
    compress         = true

    forwarded_values {
      query_string = true
      headers = ["Authorization", "Content-Type", "Accept"]
      cookies {
        forward = "all"
      }
    }
    viewer_protocol_policy = "redirect-to-https"
  }

  ordered_cache_behavior {
    path_pattern     = "/us/*"
    target_origin_id = "apigw-us-east-1"
    allowed_methods  = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods   = ["GET", "HEAD"]
    compress         = true
    viewer_protocol_policy = "redirect-to-https"

    forwarded_values {
      query_string = true
      headers = ["Authorization", "Content-Type", "Accept"]
      cookies {
        forward = "all"
      }
    }
  }

  viewer_certificate {
    acm_certificate_arn      = var.acm_certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  web_acl_id = var.waf_acl_id
  depends_on = [aws_vpc_endpoint.api_gw]
}

# Example: API Gateway private API with a VPC endpoint
resource "aws_api_gateway_rest_api" "private_api" {
  name        = "internal-service"
  endpoint_configuration {
    types = ["PRIVATE"]
    vpc_endpoint_ids = [aws_vpc_endpoint.api_gw.id]
  }
}

resource "aws_vpc_endpoint" "api_gw" {
  vpc_id            = var.vpc_id
  service_name      = "com.amazonaws.${var.aws_region}.execute-api"
  vpc_endpoint_type = "Interface"
  security_group_ids = [var.sg_id]
  subnet_ids        = var.subnet_ids
}

# Route53 Private Hosted Zone for internal DNS (split-horizon)
resource "aws_route53_zone" "private_api" {
  name = var.api_domain_name

  vpc {
    vpc_id = var.vpc_id
  }

  tags = {
    Name = "private-api-zone"
  }
}

# Route53 Record pointing internal traffic to VPC Endpoint
resource "aws_route53_record" "internal_api" {
  zone_id = aws_route53_zone.private_api.zone_id
  name    = var.api_domain_name
  type    = "A"
  alias {
    name                   = aws_vpc_endpoint.api_gw.dns_entry[0].dns_name
    zone_id                = aws_vpc_endpoint.api_gw.dns_entry[0].zone_id
    evaluate_target_health = true
  }
}

# Public Route53 Record for external traffic (points to CloudFront)
resource "aws_route53_zone" "public_api" {
  name = var.api_domain_name

  tags = {
    Name = "public-api-zone"
  }
}

resource "aws_route53_record" "cloudfront_api" {
  zone_id = aws_route53_zone.public_api.zone_id
  name    = var.api_domain_name
  type    = "A"
  alias {
    name                   = aws_cloudfront_distribution.api_global.domain_name
    zone_id                = aws_cloudfront_distribution.api_global.hosted_zone_id
    evaluate_target_health = false
  }
}

# Resource policy for API Gateway (EU) - Allow only CloudFront and VPC Endpoint
data "aws_iam_policy_document" "api_gw_policy_eu" {
  statement {
    sid    = "AllowCloudFrontAndVpcEndpoint"
    effect = "Allow"
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    actions = [
      "execute-api:Invoke"
    ]
    resources = [
      "arn:aws:execute-api:${var.aws_region}:${var.aws_account_id}:*/*/*"
    ]
    condition {
      test     = "StringEquals"
      variable = "aws:SourceVpc"
      values   = [var.vpc_id]
    }
  }

  statement {
    sid    = "AllowCloudFrontEdges"
    effect = "Allow"
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    actions = [
      "execute-api:Invoke"
    ]
    resources = [
      "arn:aws:execute-api:${var.aws_region}:${var.aws_account_id}:*/*/*"
    ]
    condition {
      test     = "StringLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:cloudfront:::distribution/${aws_cloudfront_distribution.api_global.id}"]
    }
  }

  statement {
    sid       = "DenyAllOthers"
    effect    = "Deny"
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    actions = [
      "execute-api:Invoke"
    ]
    resources = [
      "arn:aws:execute-api:${var.aws_region}:${var.aws_account_id}:*/*/*"
    ]
    condition {
      test     = "StringNotEquals"
      variable = "aws:SourceVpc"
      values   = [var.vpc_id]
    }
    condition {
      test     = "StringNotLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:cloudfront:::distribution/${aws_cloudfront_distribution.api_global.id}"]
    }
  }
}

# Public API Gateway (EU) - Protected by resource policy
resource "aws_api_gateway_rest_api" "public_api_eu" {
  name            = "public-api-eu"
  policy          = data.aws_iam_policy_document.api_gw_policy_eu.json
  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

# Public API Gateway (US) - with similar resource policy
data "aws_iam_policy_document" "api_gw_policy_us" {
  statement {
    sid    = "AllowCloudFrontAndVpcEndpoint"
    effect = "Allow"
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    actions = [
      "execute-api:Invoke"
    ]
    resources = [
      "arn:aws:execute-api:${var.aws_region}:${var.aws_account_id}:*/*/*"
    ]
    condition {
      test     = "StringEquals"
      variable = "aws:SourceVpc"
      values   = [var.vpc_id]
    }
  }

  statement {
    sid    = "DenyAllOthers"
    effect = "Deny"
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    actions = [
      "execute-api:Invoke"
    ]
    resources = [
      "arn:aws:execute-api:${var.aws_region}:${var.aws_account_id}:*/*/*"
    ]
    condition {
      test     = "StringNotEquals"
      variable = "aws:SourceVpc"
      values   = [var.vpc_id]
    }
  }
}

resource "aws_api_gateway_rest_api" "public_api_us" {
  name            = "public-api-us"
  policy          = data.aws_iam_policy_document.api_gw_policy_us.json
  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

# Variables for illustration
variable "aws_region" {
  type = string
}

variable "aws_profile" {
  type = string
}

variable "aws_account_id" {
  type = string
}

variable "acm_certificate_arn" {
  type = string
}

variable "waf_acl_id" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "sg_id" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}

variable "apigw_eu_domain" {
  type = string
}

variable "apigw_us_domain" {
  type = string
}

variable "api_domain_name" {
  type        = string
  description = "The fully qualified domain name for the API (e.g., api.allianz-trade.com)"
}
