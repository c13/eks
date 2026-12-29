variable "name" {
  description = "Name of the environment; also the EKS cluster name used in discovery tags"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,37}$", var.name))
    error_message = "name must be 3-38 characters: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "vpc_cidr" {
  description = "VPC CIDR. A /16 leaves room for /19 node subnets, which VPC CNI prefix delegation needs"
  type        = string

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0)) && tonumber(split("/", var.vpc_cidr)[1]) <= 18
    error_message = "vpc_cidr must be a valid IPv4 CIDR of /18 or larger."
  }
}

variable "az_count" {
  description = "Number of Availability Zones with subnets. EKS requires at least two for the control plane"
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "az_count must be 2 or 3."
  }
}

variable "node_az_count" {
  description = "Number of Availability Zones that run nodes"
  type        = number

  validation {
    condition     = var.node_az_count >= 1 && var.node_az_count <= var.az_count
    error_message = "node_az_count must be between 1 and az_count."
  }
}

variable "private_nodes" {
  description = "true: nodes in private subnets behind one NAT Gateway per AZ. false: nodes in public subnets without NAT (sandbox only)"
  type        = bool
}

variable "flow_logs_retention_days" {
  description = "CloudWatch retention of VPC flow logs in days. 0 disables flow logs"
  type        = number
  default     = 0
}
