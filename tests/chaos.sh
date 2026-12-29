#!/bin/bash
# Runs chaos experiments against the sample workload and measures availability.
#   chaos.sh                 all Chaos Mesh experiments
#   chaos.sh pod-kill ...    selected experiments
#   chaos.sh spot-interruption | node-termination    AWS FIS, terminates a real node
source "$(dirname "$0")/../scripts/lib.sh"
require aws kubectl

# Three independent guards: the environment name, the cluster and the namespace annotation.
[[ "$ENV" == sandbox ]] || die "chaos experiments are allowed only in sandbox"
check_account
use_cluster
NS=chaos-sandbox
kubectl get namespace "$NS" >/dev/null 2>&1 || die "enable sample_workloads in live/sandbox/env.hcl first"
[[ "$(kubectl get namespace "$NS" -o jsonpath='{.metadata.annotations.chaos-mesh\.org/inject}')" == enabled ]] ||
  die "$NS is not annotated for chaos"

DIR="$ROOT/chaos/experiments"
# Share of successful requests in percent below which an experiment fails. Associative arrays would be
# shorter, but bash 3.2 does not have them.
slo() {
  case "$1" in
    network-latency) echo 99 ;;
    pod-kill | cpu-stress | memory-stress | spot-interruption) echo 95 ;;
    node-termination) echo 90 ;;
    network-loss) echo 80 ;;
    *) die "unknown experiment: $1" ;;
  esac
}

# Seconds to measure. Replacing a node takes minutes.
duration() {
  case "$1" in
    spot-interruption | node-termination) echo 300 ;;
    *) echo 60 ;;
  esac
}

if (($#)); then experiments=("$@"); else experiments=(pod-kill network-latency network-loss cpu-stress memory-stress); fi

current=""
cleanup() {
  [[ -z "$current" || ! -f "$DIR/$current.yaml" ]] || kubectl delete -f "$DIR/$current.yaml" --ignore-not-found --timeout=2m >/dev/null 2>&1 || true
  kubectl -n "$NS" delete pod client --ignore-not-found --wait=false >/dev/null 2>&1 || true
  rm -f "$KUBECONFIG"
}
trap cleanup EXIT

log "steady state"
for arch in amd64 arm64; do kubectl -n "$NS" rollout status "deploy/echo-$arch" --timeout=10m >/dev/null; done
kubectl -n "$NS" delete pod client --ignore-not-found >/dev/null
# The client runs on the system node, so that node experiments do not kill the measurement.
kubectl apply -f - >/dev/null <<YAML
apiVersion: v1
kind: Pod
metadata: { name: client, namespace: $NS, labels: { app: client } }
spec:
  automountServiceAccountToken: false
  nodeSelector: { node-role: system }
  securityContext: { runAsNonRoot: true, runAsUser: 65534, seccompProfile: { type: RuntimeDefault } }
  containers:
    - name: client
      image: registry.k8s.io/e2e-test-images/agnhost:2.53
      args: [pause]
      securityContext: { allowPrivilegeEscalation: false, capabilities: { drop: [ALL] } }
YAML
kubectl -n "$NS" wait --for=condition=Ready pod/client --timeout=3m >/dev/null
ok "workload is healthy"

measure() { # measure <seconds>: prints "<succeeded> <total>"
  kubectl -n "$NS" exec client -- sh -c '
    end=$(($(date +%s) + '"$1"')); good=0; total=0
    while [ "$(date +%s)" -lt "$end" ]; do
      total=$((total + 1))
      curl -s -o /dev/null -f -m 3 http://echo/healthz && good=$((good + 1))
      sleep 0.2
    done
    echo "$good $total"'
}

failed=0
for name in "${experiments[@]}"; do
  target="$(slo "$name")" # exits on an unknown name
  log "$name"
  current="$name"
  if [[ -f "$DIR/$name.yaml" ]]; then
    kubectl get crd podchaos.chaos-mesh.org >/dev/null 2>&1 || die "enable chaos_mesh in live/sandbox/env.hcl first"
    kubectl apply -f "$DIR/$name.yaml" >/dev/null
    kind="$(sed -nE 's/^kind: (.*)/\1/p' "$DIR/$name.yaml" | tr '[:upper:]' '[:lower:]')"
    # Without this check an experiment that was never injected would look like a success.
    wait_for 60 "fault is injected" kubectl -n "$NS" wait "$kind/$name" --for=condition=AllInjected --timeout=5s
  else
    template="$(aws fis list-experiment-templates --region "$AWS_REGION" \
      --query "experimentTemplates[?tags.Name=='$CLUSTER-$name'].id | [0]" --output text)"
    [[ "$template" != None ]] || die "enable fis in live/sandbox/env.hcl first"
    aws fis start-experiment --region "$AWS_REGION" --experiment-template-id "$template" --query experiment.id --output text
  fi

  read -r good total < <(measure "$(duration "$name")")
  percent=$((good * 100 / (total > 0 ? total : 1)))
  if ((percent >= target)); then ok "availability ${percent}% (target ${target}%)"; else
    failed=1
    printf '  FAIL availability %s%% (target %s%%)\n' "$percent" "$target"
  fi

  [[ ! -f "$DIR/$name.yaml" ]] || kubectl delete -f "$DIR/$name.yaml" --timeout=2m >/dev/null
  current=""
  for arch in amd64 arm64; do kubectl -n "$NS" rollout status "deploy/echo-$arch" --timeout=10m >/dev/null; done
  ok "workload recovered"
done

((failed == 0)) || die "some experiments missed the availability target"
log "all experiments passed"
