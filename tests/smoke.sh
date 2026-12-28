#!/usr/bin/env bash
# Read-only checks after a deployment. Safe for every environment.
source "$(dirname "$0")/../scripts/lib.sh"
require aws kubectl
check_account
use_cluster

log "cluster"
status="$(aws eks describe-cluster --region "$AWS_REGION" --name "$CLUSTER" --query cluster.status --output text)"
[[ "$status" == ACTIVE ]] || die "cluster status is $status"
ok "control plane is ACTIVE"
kubectl wait --for=condition=Ready node -l node-role=system --timeout=5m >/dev/null
ok "system nodes are Ready"

log "system components"
kubectl -n kube-system rollout status deploy/coredns --timeout=3m >/dev/null && ok "CoreDNS"
kubectl -n kube-system rollout status ds/aws-node --timeout=3m >/dev/null && ok "VPC CNI"
kubectl -n kube-system rollout status ds/eks-pod-identity-agent --timeout=3m >/dev/null && ok "Pod Identity Agent"
kubectl -n kube-system rollout status deploy/karpenter --timeout=3m >/dev/null && ok "Karpenter"

log "GitOps"
wait_for 900 "root Application is Synced and Healthy" bash -c \
  '[[ "$(kubectl -n argocd get application root -o jsonpath="{.status.sync.status}/{.status.health.status}")" == Synced/Healthy ]]'
bad="$(kubectl -n argocd get applications -o jsonpath='{range .items[*]}{.metadata.name}={.status.health.status}{"\n"}{end}' | grep -v '=Healthy$' || true)"
[[ -z "$bad" ]] || die "unhealthy applications: $bad"
ok "all Applications are Healthy"

log "Karpenter configuration"
kubectl wait --for=condition=Ready ec2nodeclass/default --timeout=2m >/dev/null && ok "EC2NodeClass"
kubectl wait --for=condition=Ready nodepool --all --timeout=2m >/dev/null && ok "NodePools"
for pool in $(kubectl get nodepools -o name); do
  [[ -n "$(kubectl get "$pool" -o jsonpath='{.spec.limits.cpu}')" ]] || die "$pool has no CPU limit"
done
ok "every NodePool has limits"

log "smoke tests passed"
