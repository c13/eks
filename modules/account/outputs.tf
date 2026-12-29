output "ci_role_arns" {
  description = "Set these as AWS_PLAN_ROLE_ARN and AWS_APPLY_ROLE_ARN variables in GitHub"
  value       = { for k, r in aws_iam_role.ci : k => r.arn }
}
