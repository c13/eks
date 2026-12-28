# Runs without AWS access: terraform -chdir=modules/network test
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
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b", "us-east-1c"] }
  }
  mock_data "aws_region" {
    defaults = { region = "us-east-1" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}

variables {
  name     = "test-sandbox"
  vpc_cidr = "10.10.0.0/16"
}

run "sandbox_has_no_nat_and_one_node_az" {
  command = apply
  variables {
    node_az_count = 1
    private_nodes = false
  }
  assert {
    condition     = length(module.vpc.natgw_ids) == 0
    error_message = "Sandbox must not create NAT Gateways."
  }
  assert {
    condition     = length(output.control_plane_subnet_ids) == 2 && length(output.node_subnet_ids) == 1
    error_message = "The control plane needs two AZs, sandbox nodes run in one."
  }
  assert {
    condition     = length(module.vpc.private_subnets) == 0 && output.nodes_have_public_ip
    error_message = "Sandbox nodes run in public subnets."
  }
}

run "production_has_nat_per_az_and_private_nodes" {
  command = apply
  variables {
    node_az_count            = 2
    private_nodes            = true
    flow_logs_retention_days = 14
  }
  assert {
    condition     = length(module.vpc.natgw_ids) == 2
    error_message = "Production needs one NAT Gateway per AZ."
  }
  assert {
    condition     = output.node_subnet_ids == module.vpc.private_subnets && !output.nodes_have_public_ip
    error_message = "Production nodes must run in private subnets."
  }
}

run "rejects_single_az_control_plane" {
  command = plan
  variables {
    az_count      = 1
    node_az_count = 1
    private_nodes = false
  }
  expect_failures = [var.az_count]
}
