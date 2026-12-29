locals {
  cluster_subnet_ids = var.private_nodes ? module.vpc.private_subnets : module.vpc.public_subnets
}

output "vpc_id" {
  description = "VPC ID"
  value       = module.vpc.vpc_id
}

output "control_plane_subnet_ids" {
  description = "Subnets for the EKS control plane network interfaces, always in at least two AZs"
  value       = local.cluster_subnet_ids
}

output "node_subnet_ids" {
  description = "Subnets that run nodes"
  value       = slice(local.cluster_subnet_ids, 0, var.node_az_count)
}

output "nodes_have_public_ip" {
  description = "Whether nodes need a public IP to reach the internet"
  value       = !var.private_nodes
}
