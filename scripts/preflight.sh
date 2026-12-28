#!/usr/bin/env bash
# Checks everything that would otherwise fail in the middle of a deployment.
source "$(dirname "$0")/lib.sh"

require aws terraform terragrunt kubectl
check_account

: "${GITOPS_REPO_URL:?set GITOPS_REPO_URL in .env}"
revision="${GITOPS_REVISION:-main}"
git ls-remote --exit-code "$GITOPS_REPO_URL" "$revision" >/dev/null ||
  die "$GITOPS_REPO_URL has no revision '$revision'. Argo CD reads this repository from GitHub: push the branch first"

if [[ "$ENV" == sandbox ]]; then
  [[ -n "${API_ALLOWED_CIDRS:-}" ]] || die "set API_ALLOWED_CIDRS in .env, for example \"\$(curl -s https://checkip.amazonaws.com)/32\""
fi

# EC2 Spot needs this role once per account. Without it Karpenter cannot launch Spot nodes.
if ! aws iam get-role --role-name AWSServiceRoleForEC2Spot >/dev/null 2>&1; then
  log "creating the EC2 Spot service-linked role"
  aws iam create-service-linked-role --aws-service-name spot.amazonaws.com >/dev/null
fi

ok "account $AWS_ACCOUNT_ID, region $AWS_REGION, environment $ENV"
