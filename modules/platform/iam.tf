locals {
  # One entry per component that calls AWS APIs.
  pod_identities = {
    aws_load_balancer_controller = { namespace = "kube-system", service_account = "aws-load-balancer-controller" }
    external_dns                 = { namespace = "external-dns", service_account = "external-dns" }
    external_secrets             = { namespace = "external-secrets", service_account = "external-secrets" }
    fluent_bit                   = { namespace = "logging", service_account = "aws-for-fluent-bit" }
    velero                       = { namespace = "velero", service_account = "velero-server" }
  }
}

data "aws_route53_zone" "this" {
  count = var.features.external_dns ? 1 : 0
  name  = var.domain
}

module "pod_identity" {
  source   = "terraform-aws-modules/eks-pod-identity/aws"
  version  = "2.12.0"
  for_each = { for k, v in local.pod_identities : k => v if var.features[k] }

  name            = "${var.name}-${replace(each.key, "_", "-")}"
  use_name_prefix = false

  attach_aws_lb_controller_policy = each.key == "aws_load_balancer_controller"

  attach_external_dns_policy    = each.key == "external_dns"
  external_dns_hosted_zone_arns = [for z in data.aws_route53_zone.this : z.arn]

  # Only secrets under the environment prefix, not the whole account.
  attach_external_secrets_policy        = each.key == "external_secrets"
  external_secrets_ssm_parameter_arns   = []
  external_secrets_kms_key_arns         = []
  external_secrets_secrets_manager_arns = ["arn:${local.partition}:secretsmanager:${local.region}:${local.account_id}:secret:${var.name}/*"]

  attach_velero_policy       = each.key == "velero"
  velero_s3_bucket_arns      = [for b in aws_s3_bucket.backup : b.arn]
  velero_s3_bucket_path_arns = [for b in aws_s3_bucket.backup : "${b.arn}/*"]

  attach_custom_policy = each.key == "fluent_bit"
  policy_statements = each.key == "fluent_bit" ? [{
    actions   = ["logs:CreateLogStream", "logs:DescribeLogStreams", "logs:PutLogEvents"]
    resources = [for g in aws_cloudwatch_log_group.containers : "${g.arn}:*"]
  }] : []

  associations = {
    this = {
      cluster_name    = var.name
      namespace       = each.value.namespace
      service_account = each.value.service_account
    }
  }
}
