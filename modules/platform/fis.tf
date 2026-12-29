# AWS Fault Injection Service: real Spot interruption and node termination. Templates cost nothing
# until an experiment is started with `make chaos-test`.
locals {
  fis_experiments = var.features.fis ? {
    spot-interruption = {
      action     = "aws:ec2:send-spot-instance-interruptions"
      target_key = "SpotInstances"
      type       = "aws:ec2:spot-instance"
      parameters = { durationBeforeInterruption = "PT2M" }
    }
    node-termination = {
      action     = "aws:ec2:terminate-instances"
      target_key = "Instances"
      type       = "aws:ec2:instance"
      parameters = {}
    }
  } : {}
}

data "aws_iam_policy_document" "fis_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["fis.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

data "aws_iam_policy_document" "fis" {
  statement {
    sid       = "Discover"
    actions   = ["ec2:DescribeInstances"]
    resources = ["*"]
  }

  # The tag condition keeps the role harmless outside this cluster even with a wrong template.
  statement {
    sid       = "DisruptSandboxNodes"
    actions   = ["ec2:SendSpotInstanceInterruptions", "ec2:TerminateInstances"]
    resources = ["arn:${local.partition}:ec2:${local.region}:${local.account_id}:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/karpenter.sh/discovery"
      values   = [var.name]
    }
  }
}

resource "aws_iam_role" "fis" {
  count              = var.features.fis ? 1 : 0
  name               = "${var.name}-fis"
  assume_role_policy = data.aws_iam_policy_document.fis_assume.json
}

resource "aws_iam_role_policy" "fis" {
  count  = var.features.fis ? 1 : 0
  name   = "disrupt-sandbox-nodes"
  role   = aws_iam_role.fis[0].id
  policy = data.aws_iam_policy_document.fis.json
}

resource "aws_fis_experiment_template" "this" {
  for_each    = local.fis_experiments
  description = "${var.name}: ${each.key} of one Karpenter node"
  role_arn    = aws_iam_role.fis[0].arn

  stop_condition {
    source = "none"
  }

  action {
    name      = each.key
    action_id = each.value.action
    target {
      key   = each.value.target_key
      value = "one-node"
    }
    dynamic "parameter" {
      for_each = each.value.parameters
      content {
        key   = parameter.key
        value = parameter.value
      }
    }
  }

  target {
    name           = "one-node"
    resource_type  = each.value.type
    selection_mode = "COUNT(1)"

    # Set by EC2NodeClass, so the system node group is never a target.
    resource_tag {
      key   = "karpenter.sh/discovery"
      value = var.name
    }
    filter {
      path   = "State.Name"
      values = ["running"]
    }
  }

  tags = { Name = "${var.name}-${each.key}" }
}
