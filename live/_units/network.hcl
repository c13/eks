locals {
  env     = read_terragrunt_config(find_in_parent_folders("env.hcl")).locals
  profile = read_terragrunt_config("${get_repo_root()}/live/_profiles/${local.env.profile}.hcl").locals
  name    = "${get_env("PROJECT", "eks-lab")}-${local.env.environment}"
}

terraform {
  source = "${get_repo_root()}//modules/network"
}

inputs = merge(local.profile.network, {
  name     = local.name
  vpc_cidr = local.env.vpc_cidr
})
