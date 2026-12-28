#!/bin/bash
# Shared helpers. Source it, do not run it.
# All scripts must work with bash 3.2, the version that macOS ships.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV="${ENV:-sandbox}"
PROJECT="${PROJECT:-eks-lab}"
CLUSTER="${PROJECT}-${ENV}"
export AWS_PAGER=""

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok() { printf '\033[1;32m ok\033[0m %s\n' "$*"; }
die() {
  printf '\033[1;31merror\033[0m %s\n' "$*" >&2
  exit 1
}

require() {
  local tool
  for tool in "$@"; do
    command -v "$tool" >/dev/null || die "$tool is not installed"
  done
}

check_account() {
  : "${AWS_REGION:?set AWS_REGION in .env}" "${AWS_ACCOUNT_ID:?set AWS_ACCOUNT_ID in .env}"
  local actual
  actual="$(aws sts get-caller-identity --query Account --output text)"
  [[ "$actual" == "$AWS_ACCOUNT_ID" ]] || die "credentials belong to account $actual, expected $AWS_ACCOUNT_ID"
}

cluster_exists() {
  aws eks describe-cluster --region "$AWS_REGION" --name "$CLUSTER" >/dev/null 2>&1
}

# A private kubeconfig: tests never touch the current context of the user.
use_cluster() {
  KUBECONFIG="$(mktemp)"
  export KUBECONFIG
  trap 'rm -f "$KUBECONFIG"' EXIT
  aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER" >/dev/null
  kubectl version >/dev/null 2>&1 || die "cannot reach $CLUSTER: check API_ALLOWED_CIDRS and your access entry"
}

# wait_for <seconds> <description> <command...>
wait_for() {
  local timeout="$1" what="$2" deadline
  shift 2
  deadline=$((SECONDS + timeout))
  until "$@" >/dev/null 2>&1; do
    ((SECONDS < deadline)) || die "timed out after ${timeout}s: $what"
    sleep 5
  done
  ok "$what"
}
