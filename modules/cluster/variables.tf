variable "name" {
  description = "EKS cluster name"
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes minor version, for example 1.36"
  type        = string

  validation {
    condition     = can(regex("^1\\.[0-9]{2}$", var.kubernetes_version))
    error_message = "kubernetes_version must look like 1.36."
  }
}

variable "vpc_id" {
  description = "VPC ID"
  type        = string
}

variable "control_plane_subnet_ids" {
  description = "Subnets for control plane network interfaces, at least two AZs"
  type        = list(string)
}

variable "node_subnet_ids" {
  description = "Subnets for the system node group"
  type        = list(string)
}

variable "endpoint_public_access_cidrs" {
  description = "CIDRs allowed to reach the public API endpoint. Empty list disables the public endpoint"
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for c in var.endpoint_public_access_cidrs : can(cidrhost(c, 0)) && !endswith(c, "/0")])
    error_message = "endpoint_public_access_cidrs must be valid CIDRs and must not open the API to the whole internet."
  }
}

variable "grant_creator_admin" {
  description = "Grant cluster admin to the identity that runs Terraform. Use only when a single identity runs both plan and apply, otherwise every plan shows a diff"
  type        = bool
}

variable "admin_principal_arns" {
  description = "IAM role or user ARNs with cluster admin access"
  type        = list(string)
  default     = []

  validation {
    condition     = var.grant_creator_admin || length(var.admin_principal_arns) > 0
    error_message = "Set admin_principal_arns when grant_creator_admin is false, otherwise nobody can access the cluster."
  }
}

variable "view_principal_arns" {
  description = "IAM role ARNs with read-only access including Secrets. Needed by the CI plan role to read Helm releases"
  type        = list(string)
  default     = []
}

variable "enabled_log_types" {
  description = "Control plane log types sent to CloudWatch"
  type        = list(string)
}

variable "log_retention_days" {
  description = "Retention of control plane logs in days"
  type        = number
}

variable "customer_managed_kms_key" {
  description = "Encrypt Kubernetes Secrets with a customer managed KMS key. When false EKS uses an AWS owned key"
  type        = bool
}

variable "deletion_protection" {
  description = "Block cluster deletion through the EKS API"
  type        = bool
}

variable "system_node_group" {
  description = "Managed node group for Karpenter and other system components"
  type = object({
    ami_type            = string
    ami_release_version = string
    capacity_type       = string
    instance_types      = list(string)
    min_size            = number
    max_size            = number
    desired_size        = number
    dedicated           = bool
  })

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.system_node_group.capacity_type)
    error_message = "capacity_type must be ON_DEMAND or SPOT."
  }

  validation {
    condition     = startswith(var.system_node_group.ami_release_version, "${var.kubernetes_version}.")
    error_message = "ami_release_version must match kubernetes_version."
  }
}

variable "enable_ebs_csi" {
  description = "Install the EBS CSI driver. Needed only when workloads use persistent volumes"
  type        = bool
}

variable "enable_metrics_server" {
  description = "Install Metrics Server. Needed for HPA and kubectl top"
  type        = bool
}

variable "coredns_replicas" {
  description = "Number of CoreDNS replicas"
  type        = number
}

variable "addon_versions" {
  description = "Pinned EKS addon versions by addon name. Get them with scripts/addon-versions.sh"
  type        = map(string)
  default     = {}
}

variable "require_pinned_addons" {
  description = "Fail when an enabled addon has no pinned version"
  type        = bool
}
