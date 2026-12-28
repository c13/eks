# Lowest cost: one AZ, Spot, no NAT Gateway, minimum addons, short retention.
locals {
  versions = read_terragrunt_config("${get_repo_root()}/live/_versions.hcl").locals

  network = {
    az_count                 = 2 # EKS requirement for the control plane
    node_az_count            = 1
    private_nodes            = false
    flow_logs_retention_days = 0
  }

  cluster = {
    # A single person runs both plan and apply.
    grant_creator_admin      = true
    enabled_log_types        = []
    log_retention_days       = 1
    customer_managed_kms_key = false
    deletion_protection      = false
    coredns_replicas         = 1
    require_pinned_addons    = false
    system_node_group = {
      ami_type            = "AL2023_ARM_64_STANDARD"
      ami_release_version = "${local.versions.ami_kubelet}-${local.versions.ami_release}"
      capacity_type       = "SPOT"
      # Several types of the same size: Spot picks the pool with the most spare capacity.
      instance_types = ["t4g.large", "m6g.large", "m7g.large", "m8g.large", "r6g.large", "r7g.large"]
      min_size       = 1
      max_size       = 2
      desired_size   = 1
      dedicated      = false
    }
  }

  platform = {
    high_availability  = false
    log_retention_days = 1
  }

  features = {}
}
