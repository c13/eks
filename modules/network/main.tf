data "aws_region" "current" {}

data "aws_availability_zones" "available" {
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  azs      = slice(data.aws_availability_zones.available.names, 0, var.az_count)
  node_azs = slice(local.azs, 0, var.node_az_count)

  # Private /19 subnets start at the bottom of a /16, public /20 subnets at 3/4 of it,
  # so a third AZ can be added later without renumbering.
  private_subnets = [for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 3, i)]
  public_subnets  = [for i in range(var.az_count) : cidrsubnet(var.vpc_cidr, 4, 12 + i)]

  # Karpenter launches nodes only in subnets that carry this tag.
  discovery_tags = { for az in local.node_azs : az => { "karpenter.sh/discovery" = var.name } }
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.9.0"

  name = var.name
  cidr = var.vpc_cidr
  azs  = local.azs

  public_subnets  = local.public_subnets
  private_subnets = var.private_nodes ? local.private_subnets : []

  enable_nat_gateway     = var.private_nodes
  single_nat_gateway     = false
  one_nat_gateway_per_az = true

  enable_dns_hostnames    = true
  enable_dns_support      = true
  map_public_ip_on_launch = !var.private_nodes

  # The default security group is adopted and left without rules.
  manage_default_security_group = true

  enable_flow_log                                 = var.flow_logs_retention_days > 0
  create_flow_log_cloudwatch_iam_role             = var.flow_logs_retention_days > 0
  create_flow_log_cloudwatch_log_group            = var.flow_logs_retention_days > 0
  flow_log_cloudwatch_log_group_retention_in_days = var.flow_logs_retention_days > 0 ? var.flow_logs_retention_days : null

  public_subnet_tags         = { "kubernetes.io/role/elb" = "1" }
  private_subnet_tags        = { "kubernetes.io/role/internal-elb" = "1" }
  public_subnet_tags_per_az  = var.private_nodes ? {} : local.discovery_tags
  private_subnet_tags_per_az = var.private_nodes ? local.discovery_tags : {}
}

# Gateway endpoints are free and keep image layers and state traffic off the NAT Gateway.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = module.vpc.vpc_id
  service_name      = "com.amazonaws.${data.aws_region.current.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = concat(module.vpc.public_route_table_ids, module.vpc.private_route_table_ids)

  tags = { Name = "${var.name}-s3" }
}
