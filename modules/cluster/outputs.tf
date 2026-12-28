output "cluster_name" {
  description = "EKS cluster name"
  value       = module.eks.cluster_name

  # Consumers must not start before nodes and addons are ready.
  depends_on = [module.eks]
}

output "cluster_endpoint" {
  description = "Kubernetes API endpoint"
  value       = module.eks.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  description = "Base64 encoded CA certificate of the cluster"
  value       = module.eks.cluster_certificate_authority_data
}

output "karpenter_queue_name" {
  description = "SQS queue with Spot interruption and instance state events"
  value       = module.karpenter.queue_name
}

output "karpenter_node_role_name" {
  description = "IAM role name for nodes launched by Karpenter"
  value       = module.karpenter.node_iam_role_name
}

output "unpinned_addons" {
  description = "Enabled EKS addons that still use the AWS default version"
  value       = local.unpinned_addons
}
