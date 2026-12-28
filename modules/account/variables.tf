variable "project" {
  description = "Project name, prefix of all resource names"
  type        = string
}

variable "github_repository" {
  description = "GitHub repository allowed to assume CI roles, as owner/name. Empty disables CI roles"
  type        = string
  default     = ""

  validation {
    condition     = var.github_repository == "" || can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "github_repository must look like owner/name."
  }
}

variable "ci_environments" {
  description = "GitHub Environments that may apply changes in this AWS account"
  type        = list(string)
  default     = []
}

variable "budget_email" {
  description = "Address for budget alerts. Empty disables the budget"
  type        = string
  default     = ""
}

variable "monthly_budget_usd" {
  description = "Monthly budget of the AWS account in USD"
  type        = number
  default     = 100
}

variable "enable_cloudtrail" {
  description = "Create a multi-region CloudTrail with an S3 bucket. Turn off if the organization already has a trail"
  type        = bool
  default     = true
}

variable "cloudtrail_retention_days" {
  description = "Days to keep CloudTrail logs in S3"
  type        = number
  default     = 365
}

variable "enable_ecr_pull_through_cache" {
  description = "Cache public images (ECR Public, registry.k8s.io, Quay) in private ECR and scan them"
  type        = bool
  default     = false
}
