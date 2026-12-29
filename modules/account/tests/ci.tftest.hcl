# Runs without AWS access: terraform -chdir=modules/account test
mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "111122223333" }
  }
  mock_data "aws_region" {
    defaults = { region = "us-east-1" }
  }
}

variables {
  project = "test"
}

run "no_ci_roles_without_repository" {
  command = plan
  assert {
    condition     = length(aws_iam_role.ci) == 0
    error_message = "CI roles must not exist until a repository is set."
  }
}

run "apply_role_trusts_only_listed_environments" {
  command = plan
  variables {
    github_repository = "example/repo"
    ci_environments   = ["prod"]
  }
  assert {
    condition     = local.ci_roles.apply == ["repo:example/repo:environment:prod"]
    error_message = "The apply role must trust only GitHub Environments."
  }
  assert {
    condition     = local.ci_roles.plan == ["repo:example/repo:environment:plan-prod"]
    error_message = "The plan role must trust only plan environments."
  }
}
