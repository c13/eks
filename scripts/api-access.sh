#!/usr/bin/env bash
# Lets a CI runner reach the public API endpoint of the sandbox for the duration of a job.
#   api-access.sh open    add the public IP of this machine
#   api-access.sh close   restore API_ALLOWED_CIDRS
source "$(dirname "$0")/lib.sh"
require aws curl
[[ "$ENV" == sandbox ]] || die "only sandbox has a public API endpoint"
: "${API_ALLOWED_CIDRS:?set API_ALLOWED_CIDRS}"
check_account
cluster_exists || { log "$CLUSTER does not exist yet, nothing to change"; exit 0; }

case "${1:-}" in
  open) cidrs="$API_ALLOWED_CIDRS,$(curl -fsS https://checkip.amazonaws.com)/32" ;;
  close) cidrs="$API_ALLOWED_CIDRS" ;;
  *) die "usage: api-access.sh open | close" ;;
esac

wait_for 900 "cluster is ready for an update" bash -c \
  '[[ "$(aws eks describe-cluster --region "$AWS_REGION" --name "$1" --query cluster.status --output text)" == ACTIVE ]]' _ "$CLUSTER"
update="$(aws eks update-cluster-config --region "$AWS_REGION" --name "$CLUSTER" \
  --resources-vpc-config "endpointPublicAccess=true,publicAccessCidrs=$cidrs" --query update.id --output text)"
wait_for 900 "API access: $1" bash -c \
  '[[ "$(aws eks describe-update --region "$AWS_REGION" --name "$1" --update-id "$2" --query update.status --output text)" == Successful ]]' _ "$CLUSTER" "$update"
