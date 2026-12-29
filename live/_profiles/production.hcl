# Reliability first: two AZs, private nodes and API, On-Demand system nodes, monitoring and backup.
locals {
  versions = read_terragrunt_config("${get_repo_root()}/live/_versions.hcl").locals

  network = {
    az_count                 = 2
    node_az_count            = 2
    private_nodes            = true
    flow_logs_retention_days = 14
  }

  cluster = {
    # CI uses different roles for plan and apply, see admin_principal_arns.
    grant_creator_admin      = false
    enabled_log_types        = ["api", "audit", "authenticator"]
    log_retention_days       = 90
    customer_managed_kms_key = true
    deletion_protection      = true
    coredns_replicas         = 2
    require_pinned_addons    = true
    system_node_group = {
      ami_type            = "AL2023_ARM_64_STANDARD"
      ami_release_version = "${local.versions.ami_kubelet}-${local.versions.ami_release}"
      capacity_type       = "ON_DEMAND"
      instance_types      = ["m7g.large"]
      min_size            = 2
      max_size            = 4
      desired_size        = 2
      dedicated           = true
    }
  }

  platform = {
    high_availability  = true
    log_retention_days = 30
  }

  features = {
    ebs_csi                      = true
    aws_load_balancer_controller = true
    external_secrets             = true
    monitoring                   = true
    fluent_bit                   = true
    kyverno                      = true
    velero                       = true
  }
}
