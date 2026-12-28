locals {
  addon_names = concat(
    ["coredns", "kube-proxy", "vpc-cni", "eks-pod-identity-agent"],
    var.enable_ebs_csi ? ["aws-ebs-csi-driver"] : [],
    var.enable_metrics_server ? ["metrics-server"] : [],
  )

  addon_config = {
    coredns = jsonencode({ replicaCount = var.coredns_replicas })
    vpc-cni = jsonencode({
      # Enforces NetworkPolicy on the node, no extra controller is needed.
      enableNetworkPolicy = "true"
      env = {
        # /28 prefixes instead of single IPs: more pods per node and fewer EC2 API calls.
        ENABLE_PREFIX_DELEGATION = "true"
        WARM_PREFIX_TARGET       = "1"
      }
    })
  }

  unpinned_addons = [for name in local.addon_names : name if !contains(keys(var.addon_versions), name)]

  access_policy = "arn:${data.aws_partition.current.partition}:eks::aws:cluster-access-policy"
}

data "aws_partition" "current" {}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.31.0"

  name               = var.name
  kubernetes_version = var.kubernetes_version

  vpc_id                   = var.vpc_id
  subnet_ids               = var.node_subnet_ids
  control_plane_subnet_ids = var.control_plane_subnet_ids

  endpoint_private_access      = true
  endpoint_public_access       = length(var.endpoint_public_access_cidrs) > 0
  endpoint_public_access_cidrs = length(var.endpoint_public_access_cidrs) > 0 ? var.endpoint_public_access_cidrs : null

  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = var.grant_creator_admin
  access_entries = merge(
    { for arn in var.admin_principal_arns : arn => {
      principal_arn = arn
      policy_associations = {
        admin = {
          policy_arn   = "${local.access_policy}/AmazonEKSClusterAdminPolicy"
          access_scope = { type = "cluster" }
        }
      }
    } },
    { for arn in var.view_principal_arns : arn => {
      principal_arn = arn
      policy_associations = {
        view = {
          policy_arn   = "${local.access_policy}/AmazonEKSAdminViewPolicy"
          access_scope = { type = "cluster" }
        }
      }
    } },
  )

  # Pod Identity replaces IRSA, so the OIDC provider is not needed.
  enable_irsa = false

  enabled_log_types                      = var.enabled_log_types
  create_cloudwatch_log_group            = length(var.enabled_log_types) > 0
  cloudwatch_log_group_retention_in_days = var.log_retention_days

  create_kms_key      = var.customer_managed_kms_key
  encryption_config   = var.customer_managed_kms_key ? {} : null
  deletion_protection = var.deletion_protection

  addons = {
    for name in local.addon_names : name => {
      # most_recent defaults to true in this module and would upgrade addons on any apply.
      most_recent          = false
      addon_version        = lookup(var.addon_versions, name, null)
      before_compute       = contains(["vpc-cni", "eks-pod-identity-agent"], name)
      configuration_values = lookup(local.addon_config, name, null)
      pod_identity_association = name == "aws-ebs-csi-driver" ? [{
        role_arn        = module.ebs_csi_pod_identity.iam_role_arn
        service_account = "ebs-csi-controller-sa"
      }] : null
    }
  }

  eks_managed_node_groups = {
    system = {
      ami_type                       = var.system_node_group.ami_type
      ami_release_version            = var.system_node_group.ami_release_version
      use_latest_ami_release_version = false
      capacity_type                  = var.system_node_group.capacity_type
      instance_types                 = var.system_node_group.instance_types

      min_size     = var.system_node_group.min_size
      max_size     = var.system_node_group.max_size
      desired_size = var.system_node_group.desired_size

      labels = { "node-role" = "system" }
      taints = var.system_node_group.dedicated ? {
        critical = {
          key    = "CriticalAddonsOnly"
          value  = "true"
          effect = "NO_SCHEDULE"
        }
      } : {}

      # Pods outside the host network cannot reach node credentials with a hop limit of 1.
      metadata_options = {
        http_endpoint               = "enabled"
        http_tokens                 = "required"
        http_put_response_hop_limit = 1
      }

      block_device_mappings = {
        root = {
          device_name = "/dev/xvda"
          ebs = {
            volume_size           = 30
            volume_type           = "gp3"
            encrypted             = true
            delete_on_termination = true
          }
        }
      }

      # Session Manager instead of SSH keys and open ports.
      iam_role_additional_policies = {
        ssm = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
      }
    }
  }

  node_security_group_tags = { "karpenter.sh/discovery" = var.name }
}

module "ebs_csi_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "2.12.0"
  create  = var.enable_ebs_csi

  name                      = "${var.name}-ebs-csi"
  use_name_prefix           = false
  attach_aws_ebs_csi_policy = true
}

module "karpenter" {
  source  = "terraform-aws-modules/eks/aws//modules/karpenter"
  version = "21.31.0"

  cluster_name = module.eks.cluster_name
  namespace    = "kube-system"

  iam_role_name            = "${var.name}-karpenter"
  iam_role_use_name_prefix = false

  # A fixed name, because EC2NodeClass in gitops/ refers to it.
  node_iam_role_name            = "${var.name}-karpenter-node"
  node_iam_role_use_name_prefix = false
  node_iam_role_additional_policies = {
    ssm = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
  }

  queue_name = "${var.name}-karpenter"
}

resource "terraform_data" "addon_version_guard" {
  input = local.unpinned_addons

  lifecycle {
    precondition {
      condition     = !var.require_pinned_addons || length(local.unpinned_addons) == 0
      error_message = "Pin these EKS addons in live/_versions.hcl (see scripts/addon-versions.sh): ${join(", ", local.unpinned_addons)}."
    }
  }
}
