locals {
  env      = read_terragrunt_config(find_in_parent_folders("env.hcl")).locals
  profile  = read_terragrunt_config("${get_repo_root()}/live/_profiles/${local.env.profile}.hcl").locals
  versions = local.profile.versions
}

terraform {
  source = "${get_repo_root()}//modules/platform"
}

dependency "network" {
  config_path = "../network"

  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
  mock_outputs = {
    vpc_id               = "vpc-00000000000000000"
    nodes_have_public_ip = false
  }
}

dependency "cluster" {
  config_path = "../cluster"

  mock_outputs_allowed_terraform_commands = ["init", "validate", "plan"]
  mock_outputs = {
    cluster_name                       = "mock"
    cluster_endpoint                   = "https://mock.invalid"
    cluster_certificate_authority_data = "bW9jaw=="
    karpenter_queue_name               = "mock"
    karpenter_node_role_name           = "mock"
  }
}

inputs = merge(local.profile.platform, {
  name                               = dependency.cluster.outputs.cluster_name
  profile                            = local.env.profile
  vpc_id                             = dependency.network.outputs.vpc_id
  nodes_have_public_ip               = dependency.network.outputs.nodes_have_public_ip
  cluster_endpoint                   = dependency.cluster.outputs.cluster_endpoint
  cluster_certificate_authority_data = dependency.cluster.outputs.cluster_certificate_authority_data
  karpenter_queue_name               = dependency.cluster.outputs.karpenter_queue_name
  karpenter_node_role_name           = dependency.cluster.outputs.karpenter_node_role_name

  karpenter_version    = local.versions.karpenter
  argocd_chart_version = local.versions.argocd
  node_ami_alias       = "al2023@v${local.versions.ami_release}"

  gitops_repo_url = get_env("GITOPS_REPO_URL")
  gitops_revision = get_env("GITOPS_REVISION", "main")
  domain          = get_env("DOMAIN", "")
  features        = merge(local.profile.features, local.env.features)
})
