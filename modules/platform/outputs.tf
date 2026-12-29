output "configure_kubectl" {
  description = "Command that configures kubectl"
  value       = "aws eks update-kubeconfig --region ${local.region} --name ${var.name}"
}

output "fis_experiment_templates" {
  description = "FIS experiment template IDs by scenario"
  value       = { for k, t in aws_fis_experiment_template.this : k => t.id }
}

output "secrets_to_fill" {
  description = "Secrets Manager secrets whose values must be set manually"
  value       = [for s in aws_secretsmanager_secret.external : s.name]
}
