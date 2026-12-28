#!/usr/bin/env bash
# Destroys one environment. Load balancers, volumes and nodes are created by controllers inside the
# cluster and are unknown to Terraform, so they must go first, while the controllers still run.
source "$(dirname "$0")/lib.sh"
require aws terragrunt kubectl
check_account

if [[ "$ENV" != sandbox ]]; then
  [[ "${CONFIRM_DESTROY:-}" == "$CLUSTER" ]] || die "to destroy $ENV run: make destroy ENV=$ENV CONFIRM_DESTROY=$CLUSTER"
fi

if cluster_exists; then
  use_cluster

  log "removing applications"
  # Load balancers first: the root Application would otherwise recreate or orphan them.
  if kubectl get crd applications.argoproj.io >/dev/null 2>&1; then
    kubectl -n argocd patch application root --type merge -p '{"spec":{"syncPolicy":{"automated":null}}}' >/dev/null 2>&1 || true
  fi
  kubectl get crd gateways.gateway.networking.k8s.io >/dev/null 2>&1 &&
    kubectl delete gateways.gateway.networking.k8s.io --all -A --timeout=5m
  kubectl delete ingress --all -A --timeout=5m
  for svc in $(kubectl get svc -A -o jsonpath='{range .items[?(@.spec.type=="LoadBalancer")]}{.metadata.namespace}/{.metadata.name}{"\n"}{end}'); do
    kubectl -n "${svc%/*}" delete svc "${svc#*/}" --timeout=5m
  done

  # Cascade: the finalizer removes every child Application and its resources, including NodePools.
  kubectl -n argocd delete application root --ignore-not-found --timeout=15m

  log "removing volumes and nodes"
  kubectl delete pvc --all -A --timeout=5m
  wait_for 300 "persistent volumes are deleted" bash -c '[[ -z "$(kubectl get pv -o name)" ]]'
  if kubectl get crd nodeclaims.karpenter.sh >/dev/null 2>&1; then
    kubectl delete nodepools.karpenter.sh --all --timeout=10m
    wait_for 600 "Karpenter nodes are terminated" bash -c '[[ -z "$(kubectl get nodeclaims -o name)" ]]'
  fi
else
  log "$CLUSTER does not exist, destroying the remaining infrastructure"
fi

log "destroying infrastructure"
terragrunt run --all --non-interactive --working-dir "$ROOT/live/$ENV" -- destroy

"$ROOT/tests/orphans.sh"
