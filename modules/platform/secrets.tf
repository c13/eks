locals {
  recovery_window = var.profile == "sandbox" ? 0 : 30
}

# Ephemeral: the password exists only during apply and is never written to plan or state.
ephemeral "random_password" "grafana" {
  count   = var.features.monitoring ? 1 : 0
  length  = 32
  special = false
}

resource "aws_secretsmanager_secret" "grafana" {
  count                   = var.features.monitoring ? 1 : 0
  name                    = "${var.name}/grafana"
  description             = "Grafana admin credentials"
  recovery_window_in_days = local.recovery_window
}

resource "aws_secretsmanager_secret_version" "grafana" {
  count     = var.features.monitoring ? 1 : 0
  secret_id = aws_secretsmanager_secret.grafana[0].id
  secret_string_wo = jsonencode({
    username = "admin"
    password = ephemeral.random_password.grafana[0].result
  })
  # Increase to rotate the password.
  secret_string_wo_version = 1
}

# Values of these secrets come from external systems and are set by an operator, see docs/secrets.md.
resource "aws_secretsmanager_secret" "external" {
  for_each = {
    for name, enabled in {
      alertmanager = var.features.monitoring && var.profile == "production"
      robusta      = var.features.robusta
    } : name => enabled if enabled
  }
  name                    = "${var.name}/${each.key}"
  description             = "Set manually, see docs/secrets.md"
  recovery_window_in_days = local.recovery_window
}
