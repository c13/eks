#!/usr/bin/env bash
# Sandbox lifetime. The expiry time is a tag of the cluster, so the scheduled workflow and any
# engineer see the same value.
#   ttl.sh set [hours]   (re)start the timer, default SANDBOX_TTL_HOURS or 8
#   ttl.sh expired       exit 0 when the sandbox exists and its time is over
source "$(dirname "$0")/lib.sh"
require aws
[[ "$ENV" == sandbox ]] || die "TTL is supported only for sandbox"
check_account

case "${1:-}" in
  set)
    hours="${2:-${SANDBOX_TTL_HOURS:-8}}"
    [[ "$hours" =~ ^[0-9]+$ ]] || die "hours must be a number"
    expires=$(($(date +%s) + hours * 3600))
    arn="$(aws eks describe-cluster --region "$AWS_REGION" --name "$CLUSTER" --query cluster.arn --output text)"
    aws eks tag-resource --region "$AWS_REGION" --resource-arn "$arn" --tags "ExpiresAt=$expires"
    ok "$CLUSTER expires in ${hours}h"
    ;;
  expired)
    cluster_exists || die "$CLUSTER does not exist"
    expires="$(aws eks describe-cluster --region "$AWS_REGION" --name "$CLUSTER" --query 'cluster.tags.ExpiresAt' --output text)"
    # A cluster without the tag comes from an interrupted deploy: do not destroy it silently.
    [[ "$expires" =~ ^[0-9]+$ ]] || die "$CLUSTER has no ExpiresAt tag"
    (($(date +%s) >= expires)) || die "$CLUSTER has not expired yet"
    ok "$CLUSTER has expired"
    ;;
  *) die "usage: ttl.sh set [hours] | expired" ;;
esac
