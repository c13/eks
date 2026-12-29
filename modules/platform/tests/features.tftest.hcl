# Runs without AWS or Kubernetes access: terraform -chdir=modules/platform test
mock_provider "aws" {
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::111122223333:role/mock" }
  }
  mock_resource "aws_iam_policy" {
    defaults = { arn = "arn:aws:iam::111122223333:policy/mock" }
  }
  mock_resource "aws_cloudwatch_log_group" {
    defaults = { arn = "arn:aws:logs:us-east-1:111122223333:log-group:mock" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws", dns_suffix = "amazonaws.com" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "111122223333" }
  }
  mock_data "aws_region" {
    defaults = { region = "us-east-1" }
  }
}
mock_provider "helm" {}
mock_provider "random" {}

variables {
  name                               = "test-sandbox"
  profile                            = "sandbox"
  vpc_id                             = "vpc-00000000000000000"
  cluster_endpoint                   = "https://example.invalid"
  cluster_certificate_authority_data = "bW9jaw=="
  karpenter_queue_name               = "test"
  karpenter_node_role_name           = "test"
  nodes_have_public_ip               = true
  node_ami_alias                     = "al2023@v20261220"
  karpenter_version                  = "1.16.0"
  argocd_chart_version               = "10.20.14"
  high_availability                  = false
  gitops_repo_url                    = "https://github.com/example/repo.git"
  gitops_revision                    = "main"
  log_retention_days                 = 1
}

run "minimal_sandbox_creates_no_optional_resources" {
  command = plan
  assert {
    condition     = length(module.pod_identity) == 0 && length(aws_s3_bucket.backup) == 0 && length(aws_fis_experiment_template.this) == 0
    error_message = "All optional components must be off by default."
  }
}

run "production_set_plans" {
  command = plan
  variables {
    profile           = "production"
    high_availability = true
    features = {
      ebs_csi    = true, aws_load_balancer_controller = true, external_secrets = true, monitoring = true
      fluent_bit = true, kyverno = true, velero = true
    }
  }
  assert {
    condition     = length(module.pod_identity) == 4
    error_message = "LBC, External Secrets, Fluent Bit and Velero need Pod Identity."
  }
}

run "rejects_chaos_in_production" {
  command = plan
  variables {
    profile  = "production"
    features = { chaos_mesh = true }
  }
  expect_failures = [var.features]
}

run "rejects_monitoring_without_secret_store" {
  command = plan
  variables {
    features = { monitoring = true }
  }
  expect_failures = [var.features]
}

run "rejects_latest_ami" {
  command = plan
  variables {
    node_ami_alias = "al2023@latest"
  }
  expect_failures = [var.node_ami_alias]
}
