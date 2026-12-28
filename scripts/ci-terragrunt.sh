#!/usr/bin/env bash
# Runs terragrunt in GitHub Actions. The repository is public, and so are its logs: full output stays
# on the runner, only resource addresses and totals are printed.
#   ci-terragrunt.sh plan | apply
source "$(dirname "$0")/lib.sh"
require terragrunt
check_account
action="${1:?plan or apply}"
out="$(mktemp)"
args=()
case "$action" in
  plan)
    args=(plan -lock=false -no-color)
    ;;
  apply) args=(apply -no-color) ;;
  *) die "unknown action $action" ;;
esac

flags=(--non-interactive --working-dir "$ROOT/live/$ENV")
[[ "$action" != apply ]] || flags+=(--backend-bootstrap)
# Planning the platform unit reads Helm releases through the Kubernetes API, which is closed for
# hosted runners.
[[ "$action" != plan || "${CLUSTER_API_REACHABLE:-false}" == true ]] || flags+=(--filter '!./platform')

status=0
terragrunt run --all "${flags[@]}" -- "${args[@]}" >"$out" 2>&1 || status=$?
{
  echo "### $action $ENV"
  echo '```'
  grep -oE '(# .+ (will|must) be .+|Plan: .+|No changes\..*|Apply complete!.*)' "$out" || echo "no summary"
  # Error text without values: only the first line of every error.
  ((status == 0)) || grep -oE 'Error: .*' "$out" | sort -u
  echo '```'
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
rm -f "$out"
exit "$status"
