# CI/CD

| Workflow | When | What it does | AWS access |
|---|---|---|---|
| `ci` | Pull request into `main`, push to `main` | Format, validate and tests, lint, security, manifests, lock files, bash 3.2 on macOS: a separate job per check | None |
| `plan` | Pull request that changes `live/` or `modules/` | Plan without changes | Read-only role |
| `apply` | Manually, from `main` | Plan, approval, apply, smoke tests | Apply role |
| `sandbox-ttl` | Every hour | Deletes an expired sandbox | Apply role |

The repository is public, and so are the workflow logs. The full Terraform output therefore stays on the runner, and the report
contains only resource addresses and totals. Pull requests from forks get no AWS access.

To keep `main` from being broken, make the `ci` checks required for this branch in Settings → Rules. `plan` does not run until the
`PLAN_ENVIRONMENTS` variable is set.

## Setup

1. Set `GITHUB_REPOSITORY_NAME` and `CI_ENVIRONMENTS=sandbox,staging,prod` in `.env` and run `make deploy ENV=account`. The output
   contains the ARNs of two roles.
2. Create the GitHub Environments `sandbox`, `staging`, `prod` and `plan-sandbox`, `plan-staging`, `plan-prod`.
   **Enable Required reviewers for `prod`**: without it there is no approval step. Allow only the `main` branch for `sandbox`,
   `staging` and `prod`.
3. Set these variables in every Environment: `AWS_REGION`, `AWS_ACCOUNT_ID`, `PROJECT`, `CLUSTER_ADMIN_ARNS`,
   `CLUSTER_VIEW_ARNS`. In addition: `AWS_PLAN_ROLE_ARN` in `plan-*`, `AWS_APPLY_ROLE_ARN` in the others, `API_ALLOWED_CIDRS` in
   both sandbox Environments.
4. Repository variables: `PLAN_ENVIRONMENTS=["sandbox"]`, `SANDBOX_TTL_ENABLED=true`, `VPC_RUNNER_LABEL`.

Put the apply role into `CLUSTER_ADMIN_ARNS` and the plan role into `CLUSTER_VIEW_ARNS`. Exception: when CI creates the sandbox, the
apply role is already an administrator and must not be listed again.

**To let the TTL workflow delete a sandbox that you created from your computer,** add the apply role to `CLUSTER_ADMIN_ARNS` in
`.env`.

## Private API and runners

GitHub-hosted runners cannot reach the production API. `apply` for staging and prod needs a self-hosted runner inside the VPC with
the label from `VPC_RUNNER_LABEL`. Do not run workflows for pull requests of a public repository on it: foreign code would get
access to the VPC.

For the same reason the plan in a pull request skips the `platform` unit. On a runner that can reach the API, enable it with the
variable `CLUSTER_API_REACHABLE=true`.

For sandbox, the workflow adds its own IP to the allowed list while it runs and removes it afterwards.

## Dependencies

Once a week Renovate proposes updates that are at least 7 days old. Major updates need manual approval in the Dependency
Dashboard. Install the [Renovate app](https://github.com/apps/renovate). It does not update Kubernetes, the AMI and the EKS
addons: see the [runbook](runbooks/upgrade.md).
