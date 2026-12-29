# GitHub Actions gets short-lived credentials through OIDC. There are no AWS keys in GitHub.
locals {
  ci_enabled = var.github_repository != ""
  oidc_host  = "token.actions.githubusercontent.com"

  # Exact subjects, no wildcards. Read-only jobs use the GitHub Environment plan-<env>, changes use <env>,
  # where prod has required reviewers.
  ci_roles = local.ci_enabled ? {
    plan  = [for env in var.ci_environments : "repo:${var.github_repository}:environment:plan-${env}"]
    apply = [for env in var.ci_environments : "repo:${var.github_repository}:environment:${env}"]
  } : {}
}

resource "aws_iam_openid_connect_provider" "github" {
  count          = local.ci_enabled ? 1 : 0
  url            = "https://${local.oidc_host}"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_policy_document" "ci_assume" {
  for_each = { for role, subjects in local.ci_roles : role => subjects if length(subjects) > 0 }

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github[0].arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values   = each.value
    }
  }
}

resource "aws_iam_role" "ci" {
  for_each             = { for role, doc in data.aws_iam_policy_document.ci_assume : role => doc.json }
  name                 = "${var.project}-ci-${each.key}"
  description          = "GitHub Actions ${each.key} for ${var.github_repository}"
  assume_role_policy   = each.value
  max_session_duration = 7200
}

# Does not include secretsmanager:GetSecretValue. Plan runs with -lock=false, so no write access is needed.
resource "aws_iam_role_policy_attachment" "ci_plan" {
  count      = contains(keys(aws_iam_role.ci), "plan") ? 1 : 0
  role       = aws_iam_role.ci["plan"].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/ReadOnlyAccess"
}

resource "aws_iam_role_policy_attachment" "ci_apply" {
  count      = contains(keys(aws_iam_role.ci), "apply") ? 1 : 0
  role       = aws_iam_role.ci["apply"].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/PowerUserAccess"
}

# PowerUserAccess excludes IAM. The apply role may manage only roles and policies of this project
# and may not change its own permissions.
data "aws_iam_policy_document" "ci_apply_iam" {
  statement {
    sid = "ManageProjectIam"
    actions = [
      "iam:*Role", "iam:*RolePolicy", "iam:*RolePolicies", "iam:*RoleTags", "iam:TagRole", "iam:UntagRole",
      "iam:UpdateAssumeRolePolicy", "iam:UpdateRoleDescription",
      "iam:*Policy", "iam:*PolicyVersion", "iam:*PolicyVersions", "iam:*PolicyTags",
      "iam:*InstanceProfile", "iam:*InstanceProfiles", "iam:*InstanceProfilesForRole", "iam:*InstanceProfileTags",
    ]
    resources = [
      "arn:${local.partition}:iam::${local.account_id}:role/${var.project}-*",
      "arn:${local.partition}:iam::${local.account_id}:role/system-${var.project}-*",
      "arn:${local.partition}:iam::${local.account_id}:role/system-eks-node-group-*",
      "arn:${local.partition}:iam::${local.account_id}:role/vpc-flow-log-role-*",
      "arn:${local.partition}:iam::${local.account_id}:policy/*",
      "arn:${local.partition}:iam::${local.account_id}:instance-profile/*",
    ]
  }

  statement {
    sid       = "DenySelfEscalation"
    effect    = "Deny"
    actions   = ["iam:*"]
    resources = ["arn:${local.partition}:iam::${local.account_id}:role/${var.project}-ci-*"]
  }

  statement {
    sid       = "Read"
    actions   = ["iam:Get*", "iam:List*"]
    resources = ["*"]
  }

  statement {
    sid       = "ServiceLinkedRoles"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["arn:${local.partition}:iam::${local.account_id}:role/aws-service-role/*"]
  }
}

resource "aws_iam_role_policy" "ci_apply" {
  count  = contains(keys(aws_iam_role.ci), "apply") ? 1 : 0
  name   = "manage-project-iam"
  role   = aws_iam_role.ci["apply"].id
  policy = data.aws_iam_policy_document.ci_apply_iam.json
}
