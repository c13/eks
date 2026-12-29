# Runs without AWS access: terraform -chdir=modules/cluster test
mock_provider "aws" {
  mock_resource "aws_eks_cluster" {
    defaults = {
      arn                   = "arn:aws:eks:us-east-1:111122223333:cluster/mock"
      certificate_authority = [{ data = "bW9jaw==" }]
      identity              = [{ oidc = [{ issuer = "https://oidc.example.invalid/id/MOCK" }] }]
    }
  }
  mock_resource "aws_launch_template" {
    defaults = { id = "lt-00000000000000000", latest_version = 1 }
  }
  mock_resource "aws_sqs_queue" {
    defaults = { arn = "arn:aws:sqs:us-east-1:111122223333:mock" }
  }
  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:us-east-1:111122223333:key/00000000-0000-0000-0000-000000000000" }
  }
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
    defaults = { account_id = "111122223333", arn = "arn:aws:iam::111122223333:role/test" }
  }
  mock_data "aws_iam_session_context" {
    defaults = { issuer_arn = "arn:aws:iam::111122223333:role/test" }
  }
}
mock_provider "tls" {}
mock_provider "time" {}
mock_provider "cloudinit" {}
mock_provider "null" {}

variables {
  name                         = "test-sandbox"
  kubernetes_version           = "1.36"
  vpc_id                       = "vpc-00000000000000000"
  control_plane_subnet_ids     = ["subnet-00000000000000001", "subnet-00000000000000002"]
  node_subnet_ids              = ["subnet-00000000000000001"]
  endpoint_public_access_cidrs = ["203.0.113.10/32"]
  grant_creator_admin          = true
  enabled_log_types            = []
  log_retention_days           = 1
  customer_managed_kms_key     = false
  deletion_protection          = false
  enable_ebs_csi               = false
  enable_metrics_server        = false
  coredns_replicas             = 1
  require_pinned_addons        = false
  system_node_group = {
    ami_type            = "AL2023_ARM_64_STANDARD"
    ami_release_version = "1.36.8-20261220"
    capacity_type       = "SPOT"
    instance_types      = ["t4g.large"]
    min_size            = 1
    max_size            = 2
    desired_size        = 1
    dedicated           = false
  }
}

run "sandbox_plans" {
  command = plan
  assert {
    condition     = length(output.unpinned_addons) == 4
    error_message = "Sandbox installs only the four mandatory addons."
  }
}

run "production_plans" {
  command = plan
  variables {
    endpoint_public_access_cidrs = []
    grant_creator_admin          = false
    admin_principal_arns         = ["arn:aws:iam::111122223333:role/admin"]
    view_principal_arns          = ["arn:aws:iam::111122223333:role/ci-plan"]
    enabled_log_types            = ["api", "audit", "authenticator"]
    log_retention_days           = 90
    customer_managed_kms_key     = true
    deletion_protection          = true
    enable_ebs_csi               = true
    enable_metrics_server        = true
    require_pinned_addons        = true
    addon_versions = {
      coredns            = "v1.0.0-eksbuild.1", kube-proxy = "v1.0.0-eksbuild.1", vpc-cni = "v1.0.0-eksbuild.1", eks-pod-identity-agent = "v1.0.0-eksbuild.1"
      aws-ebs-csi-driver = "v1.0.0-eksbuild.1", metrics-server = "v1.0.0-eksbuild.1"
    }
    system_node_group = {
      ami_type            = "AL2023_ARM_64_STANDARD"
      ami_release_version = "1.36.8-20261220"
      capacity_type       = "ON_DEMAND"
      instance_types      = ["m7g.large"]
      min_size            = 2
      max_size            = 4
      desired_size        = 2
      dedicated           = true
    }
  }
}

run "rejects_api_open_to_the_world" {
  command = plan
  variables {
    endpoint_public_access_cidrs = ["0.0.0.0/0"]
  }
  expect_failures = [var.endpoint_public_access_cidrs]
}

run "rejects_cluster_without_admins" {
  command = plan
  variables {
    grant_creator_admin = false
  }
  expect_failures = [var.admin_principal_arns]
}

run "rejects_invalid_capacity_type" {
  command = plan
  variables {
    system_node_group = {
      ami_type            = "AL2023_ARM_64_STANDARD"
      ami_release_version = "1.36.8-20261220"
      capacity_type       = "ON-DEMAND"
      instance_types      = ["t4g.large"]
      min_size            = 1
      max_size            = 2
      desired_size        = 1
      dedicated           = false
    }
  }
  expect_failures = [var.system_node_group]
}

run "production_requires_pinned_addons" {
  command = plan
  variables {
    require_pinned_addons = true
  }
  expect_failures = [terraform_data.addon_version_guard]
}
