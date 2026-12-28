data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
}

################################################################################
# Cost control
################################################################################

resource "aws_budgets_budget" "monthly" {
  count        = var.budget_email == "" ? 0 : 1
  name         = "${var.project}-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.budget_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.budget_email]
  }
}

################################################################################
# ECR pull-through cache
################################################################################

module "ecr" {
  source  = "terraform-aws-modules/ecr/aws"
  version = "3.2.1"
  count   = var.enable_ecr_pull_through_cache ? 1 : 0

  create_repository = false

  registry_pull_through_cache_rules = {
    ecr-public = { ecr_repository_prefix = "ecr-public", upstream_registry_url = "public.ecr.aws" }
    k8s        = { ecr_repository_prefix = "k8s", upstream_registry_url = "registry.k8s.io" }
    quay       = { ecr_repository_prefix = "quay", upstream_registry_url = "quay.io" }
  }

  manage_registry_scanning_configuration = true
  registry_scan_type                     = "BASIC"
  registry_scan_rules = [{
    scan_frequency = "SCAN_ON_PUSH"
    filter         = [{ filter = "*", filter_type = "WILDCARD" }]
  }]
}

# Repositories created by the cache inherit these settings; without a template old images
# are kept and billed forever.
resource "aws_ecr_repository_creation_template" "cache" {
  for_each    = var.enable_ecr_pull_through_cache ? toset(["ecr-public", "k8s", "quay"]) : []
  prefix      = each.key
  description = "Pull-through cache"
  applied_for = ["PULL_THROUGH_CACHE"]

  lifecycle_policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Expire cached images after 30 days"
      selection = {
        tagStatus   = "any"
        countType   = "sinceImagePushed"
        countUnit   = "days"
        countNumber = 30
      }
      action = { type = "expire" }
    }]
  })
}
