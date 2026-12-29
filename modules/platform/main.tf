data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  region     = data.aws_region.current.region
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  replicas   = var.high_availability ? 2 : 1

  system_scheduling = {
    nodeSelector = { "node-role" = "system" }
    tolerations  = [{ key = "CriticalAddonsOnly", operator = "Exists" }]
  }

  # Everything the GitOps layer needs to know about AWS. No secrets here: the values are
  # visible in the Argo CD Application.
  cluster_values = {
    name              = var.name
    profile           = var.profile
    region            = local.region
    accountId         = local.account_id
    vpcId             = var.vpc_id
    domain            = var.domain
    nodeRole          = var.karpenter_node_role_name
    nodePublicIp      = var.nodes_have_public_ip
    amiAlias          = var.node_ami_alias
    logGroup          = var.features.fluent_bit ? aws_cloudwatch_log_group.containers[0].name : ""
    backupBucket      = var.features.velero ? aws_s3_bucket.backup[0].bucket : ""
    secretsPathPrefix = var.name
  }
}

################################################################################
# Karpenter. Installed by Terraform, not Argo CD: Argo CD itself needs nodes.
################################################################################

# Helm installs CRDs from the main chart only once and never upgrades them.
resource "helm_release" "karpenter_crd" {
  name       = "karpenter-crd"
  namespace  = "kube-system"
  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter-crd"
  version    = var.karpenter_version
}

resource "helm_release" "karpenter" {
  name       = "karpenter"
  namespace  = "kube-system"
  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter"
  version    = var.karpenter_version
  skip_crds  = true
  wait       = true
  timeout    = 600

  values = [yamlencode({
    replicas     = local.replicas
    nodeSelector = merge({ "kubernetes.io/os" = "linux" }, local.system_scheduling.nodeSelector)
    settings = {
      clusterName       = var.name
      clusterEndpoint   = var.cluster_endpoint
      interruptionQueue = var.karpenter_queue_name
    }
    controller = {
      env = [{ name = "AWS_REGION", value = local.region }]
      resources = {
        requests = { cpu = var.high_availability ? "500m" : "200m", memory = var.high_availability ? "1Gi" : "512Mi" }
        limits   = { memory = var.high_availability ? "1Gi" : "512Mi" }
      }
    }
  })]

  depends_on = [helm_release.karpenter_crd]
}

################################################################################
# Argo CD and the root Application
################################################################################

resource "helm_release" "argocd" {
  name             = "argocd"
  namespace        = "argocd"
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.argocd_chart_version
  wait             = true
  timeout          = 600

  values = [yamlencode({
    global         = local.system_scheduling
    dex            = { enabled = false }
    notifications  = { enabled = false }
    applicationSet = { replicas = 0 }
    server         = { replicas = local.replicas, pdb = { enabled = var.high_availability, minAvailable = 1 } }
    repoServer     = { replicas = local.replicas, pdb = { enabled = var.high_availability, minAvailable = 1 } }
    configs = {
      cm = {
        # Sync waves between Applications work only when Argo CD can assess their health.
        "resource.customizations.health.argoproj.io_Application" = file("${path.module}/files/application-health.lua")
      }
    }
  })]

  depends_on = [helm_release.karpenter]
}

resource "helm_release" "root_app" {
  name      = "root-app"
  namespace = "argocd"
  chart     = "${path.module}/charts/root-app"

  values = [yamlencode({
    repoURL        = var.gitops_repo_url
    targetRevision = var.gitops_revision
    values = {
      repoURL        = var.gitops_repo_url
      targetRevision = var.gitops_revision
      cluster        = local.cluster_values
      features       = var.features
    }
  })]

  # Applications need the IAM roles on first start, otherwise pods run without credentials
  # until they are restarted.
  depends_on = [
    helm_release.argocd,
    module.pod_identity,
    aws_secretsmanager_secret_version.grafana,
  ]
}
