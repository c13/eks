variable "name" {
  description = "EKS cluster name"
  type        = string
}

variable "profile" {
  description = "Deployment profile: selects values overlays in gitops/values"
  type        = string

  validation {
    condition     = contains(["sandbox", "production"], var.profile)
    error_message = "profile must be sandbox or production."
  }
}

variable "vpc_id" {
  description = "VPC ID, passed to controllers because IMDS is not reachable from pods"
  type        = string
}

variable "cluster_endpoint" {
  description = "Kubernetes API endpoint"
  type        = string
}

variable "cluster_certificate_authority_data" {
  description = "Base64 encoded CA certificate of the cluster"
  type        = string
}

variable "karpenter_queue_name" {
  description = "SQS interruption queue"
  type        = string
}

variable "karpenter_node_role_name" {
  description = "IAM role for Karpenter nodes"
  type        = string
}

variable "nodes_have_public_ip" {
  description = "Whether Karpenter nodes need a public IP"
  type        = bool
}

variable "node_ami_alias" {
  description = "Pinned AMI alias for Karpenter nodes, for example al2023@v20261220"
  type        = string

  validation {
    condition     = can(regex("^(al2023|bottlerocket)@v[0-9.]+$", var.node_ami_alias))
    error_message = "node_ami_alias must be a pinned al2023 or bottlerocket alias. @latest replaces nodes on every AMI release."
  }
}

variable "karpenter_version" {
  description = "Karpenter chart version"
  type        = string
}

variable "argocd_chart_version" {
  description = "Argo CD chart version"
  type        = string
}

variable "high_availability" {
  description = "Run two replicas of Karpenter and Argo CD server components"
  type        = bool
}

variable "gitops_repo_url" {
  description = "HTTPS URL of this repository, read by Argo CD"
  type        = string

  validation {
    condition     = startswith(var.gitops_repo_url, "https://")
    error_message = "gitops_repo_url must be an https:// URL."
  }
}

variable "gitops_revision" {
  description = "Branch, tag or commit that Argo CD follows"
  type        = string
}

variable "domain" {
  description = "Route 53 zone managed by ExternalDNS, for example example.com. Required only for external_dns"
  type        = string
  default     = ""
}

variable "features" {
  description = "Optional platform components. Everything is off by default"
  type = object({
    ebs_csi                      = optional(bool, false)
    aws_load_balancer_controller = optional(bool, false)
    external_dns                 = optional(bool, false)
    external_secrets             = optional(bool, false)
    monitoring                   = optional(bool, false)
    fluent_bit                   = optional(bool, false)
    kyverno                      = optional(bool, false)
    velero                       = optional(bool, false)
    robusta                      = optional(bool, false)
    holmesgpt                    = optional(bool, false)
    chaos_mesh                   = optional(bool, false)
    fis                          = optional(bool, false)
    sample_workloads             = optional(bool, false)
  })
  default = {}

  validation {
    condition     = !(var.features.monitoring || var.features.robusta) || var.features.external_secrets
    error_message = "monitoring and robusta read credentials from Secrets Manager: enable external_secrets too."
  }

  validation {
    condition     = !var.features.robusta || var.features.monitoring
    error_message = "robusta investigates alerts from Alertmanager: enable monitoring too."
  }

  validation {
    condition     = !var.features.holmesgpt || var.features.robusta
    error_message = "holmesgpt is deployed as part of the robusta chart: enable robusta too."
  }

  validation {
    condition     = !var.features.external_dns || (var.domain != "" && var.features.aws_load_balancer_controller)
    error_message = "external_dns needs domain and aws_load_balancer_controller."
  }

  validation {
    condition     = !(var.features.chaos_mesh || var.features.fis) || var.profile == "sandbox"
    error_message = "chaos_mesh and fis are allowed only in the sandbox profile."
  }

  validation {
    condition     = !(var.features.velero || (var.features.monitoring && var.profile == "production")) || var.features.ebs_csi
    error_message = "velero and production monitoring use EBS volumes: enable ebs_csi too."
  }
}

variable "log_retention_days" {
  description = "Retention of container logs in CloudWatch"
  type        = number
}

variable "backup_retention_days" {
  description = "Days to keep Velero backup objects in S3. Must exceed the backup TTL in gitops/values/velero.yaml"
  type        = number
  default     = 45
}
