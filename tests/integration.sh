#!/usr/bin/env bash
# Creates real nodes, so it costs money. Verifies what static checks cannot: node provisioning on
# both architectures, network policy, IMDS isolation, volumes and scale down.
source "$(dirname "$0")/../scripts/lib.sh"
require aws kubectl
[[ "$ENV" != prod ]] || die "integration tests are not allowed in prod"
check_account
use_cluster

NS=integration-test
cleanup() {
  kubectl delete namespace "$NS" --ignore-not-found --wait=false >/dev/null 2>&1 || true
  rm -f "$KUBECONFIG"
}
trap cleanup EXIT

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl label namespace "$NS" pod-security.kubernetes.io/enforce=restricted --overwrite >/dev/null

IMAGE=registry.k8s.io/e2e-test-images/agnhost:2.53
pod() { # pod <name> <arch> <volume yaml or empty> <args...>
  local name="$1" arch="$2" claim="$3"
  shift 3
  cat <<YAML
apiVersion: v1
kind: Pod
metadata: { name: $name, namespace: $NS, labels: { app: $name } }
spec:
  automountServiceAccountToken: false
  nodeSelector: { node-role: apps, kubernetes.io/arch: $arch }
  securityContext: { runAsNonRoot: true, runAsUser: 65534, fsGroup: 65534, seccompProfile: { type: RuntimeDefault } }
  containers:
    - name: main
      image: $IMAGE
      args: [$(printf '"%s",' "$@")]
      resources: { requests: { cpu: 100m, memory: 64Mi }, limits: { memory: 128Mi } }
      securityContext: { allowPrivilegeEscalation: false, capabilities: { drop: [ALL] } }
$([[ -z "$claim" ]] || printf '      volumeMounts: [{ name: data, mountPath: /data }]\n  volumes: [{ name: data, persistentVolumeClaim: { claimName: %s } }]\n' "$claim")
YAML
}

log "Karpenter provisions both architectures"
for arch in amd64 arm64; do pod "web-$arch" "$arch" "" netexec --http-port=8080 | kubectl apply -f - >/dev/null; done
for arch in amd64 arm64; do
  kubectl -n "$NS" wait --for=condition=Ready "pod/web-$arch" --timeout=10m >/dev/null
  node="$(kubectl -n "$NS" get pod "web-$arch" -o jsonpath='{.spec.nodeName}')"
  ok "$arch node $node ($(kubectl get node "$node" -o jsonpath='{.metadata.labels.karpenter\.sh/capacity-type}'))"
done

log "pods cannot reach node credentials"
if kubectl -n "$NS" exec web-amd64 -- curl -s -m 5 -X PUT http://169.254.169.254/latest/api/token \
  -H 'X-aws-ec2-metadata-token-ttl-seconds: 60' | grep -q .; then
  die "IMDS is reachable from a pod"
fi
ok "IMDS is blocked"

log "NetworkPolicy is enforced"
ip="$(kubectl -n "$NS" get pod web-arm64 -o jsonpath='{.status.podIP}')"
probe=(kubectl -n "$NS" exec web-amd64 -- /agnhost connect "$ip:8080" --timeout=3s)
wait_for 60 "traffic is allowed without a policy" "${probe[@]}"
kubectl apply -f - >/dev/null <<YAML
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: deny, namespace: $NS }
spec: { podSelector: { matchLabels: { app: web-arm64 } }, policyTypes: [Ingress] }
YAML
wait_for 60 "traffic is denied by a policy" bash -c '! "$@"' _ "${probe[@]}"

if kubectl get storageclass gp3 >/dev/null 2>&1; then
  log "volumes"
  kubectl apply -f - >/dev/null <<YAML
apiVersion: v1
kind: PersistentVolumeClaim
metadata: { name: data, namespace: $NS }
spec: { storageClassName: gp3, accessModes: [ReadWriteOnce], resources: { requests: { storage: 1Gi } } }
YAML
  pod writer amd64 data netexec --http-port=8080 | kubectl apply -f - >/dev/null
  kubectl -n "$NS" wait --for=condition=Ready pod/writer --timeout=10m >/dev/null
  kubectl -n "$NS" exec writer -- sh -c 'echo ok >/data/probe && grep -q ok /data/probe'
  ok "gp3 volume is writable"
fi

log "scale down"
before="$(kubectl get nodeclaims -o name | sort)"
kubectl delete namespace "$NS" --timeout=5m >/dev/null
if [[ "$ENV" == sandbox ]]; then
  wait_for 900 "Karpenter removed unused nodes" bash -c '[[ "$(kubectl get nodeclaims -o name | sort)" != "$1" ]]' _ "$before"
fi

log "integration tests passed"
