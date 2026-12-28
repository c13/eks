locals {
  env      = read_terragrunt_config(find_in_parent_folders("env.hcl")).locals
  profile  = read_terragrunt_config("${get_repo_root()}/live/_profiles/${local.env.profile}.hcl").locals
  versions = local.profile.versions
  features = merge(local.profile.features, local.env.features)
  name     = "${get_env("PROJECT", "eks-lab")}-${local.env.environment}"

  # Comma separated lists from the environment.
  api_cidrs  = compact(split(",", get_env("API_ALLOWED_CIDRS", "")))
  admin_arns = compact(split(",", get_env("CLUSTER_ADMIN_ARNS", "")))
  view_arns  = compact(split(",", get_env("CLUSTER_VIEW_ARNS", "")))
}

terraform {
  source = "${get_repo_root()}//modules/cluster"
}

dependency "network" {
  config_path = "../network"

  # Used only before the first apply. Never allowed for apply and destroy.
  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
  mock_outputs = {
    vpc_id                   = "vpc-00000000000000000"
    control_plane_subnet_ids = ["subnet-00000000000000000", "subnet-00000000000000001"]
    node_subnet_ids          = ["subnet-00000000000000000"]
  }
}

inputs = merge(local.profile.cluster, {
  name                     = local.name
  kubernetes_version       = local.versions.kubernetes
  addon_versions           = local.versions.addons
  vpc_id                   = dependency.network.outputs.vpc_id
  control_plane_subnet_ids = dependency.network.outputs.control_plane_subnet_ids
  node_subnet_ids          = dependency.network.outputs.node_subnet_ids

  # The production profile keeps the API private whatever the environment variable says.
  endpoint_public_access_cidrs = local.env.profile == "sandbox" ? local.api_cidrs : []
  admin_principal_arns         = local.admin_arns
  view_principal_arns          = local.view_arns
  enable_ebs_csi               = lookup(local.features, "ebs_csi", false)
  enable_metrics_server        = local.env.profile == "production"
})
