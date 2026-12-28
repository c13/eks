#!/usr/bin/env bash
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
# Below this share of successful requests an experiment fails.
declare -A SLO=([pod-kill]=95 [network-latency]=99 [network-loss]=80 [cpu-stress]=95 [memory-stress]=95 [spot-interruption]=95 [node-termination]=90)
declare -A DURATION=([pod-kill]=60 [spot-interruption]=300 [node-termination]=300)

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
  [[ -n "${SLO[$name]:-}" ]] || die "unknown experiment: $name"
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

  read -r good total < <(measure "${DURATION[$name]:-60}")
  percent=$((good * 100 / (total > 0 ? total : 1)))
  if ((percent >= SLO[$name])); then ok "availability ${percent}% (target ${SLO[$name]}%)"; else
    failed=1
    printf '  FAIL availability %s%% (target %s%%)\n' "$percent" "${SLO[$name]}"
  fi

  [[ ! -f "$DIR/$name.yaml" ]] || kubectl delete -f "$DIR/$name.yaml" --timeout=2m >/dev/null
  current=""
  for arch in amd64 arm64; do kubectl -n "$NS" rollout status "deploy/echo-$arch" --timeout=10m >/dev/null; done
  ok "workload recovered"
done

((failed == 0)) || die "some experiments missed the availability target"
log "all experiments passed"
