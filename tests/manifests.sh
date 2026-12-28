#!/usr/bin/env bash
# Renders the GitOps layer exactly as Argo CD does and validates it. Needs internet, not AWS.
source "$(dirname "$0")/../scripts/lib.sh"
require helm kubeconform python3
cd "$ROOT" || exit

OUT=.rendered/manifests # validated
TMP=.rendered/values    # intermediate files
rm -rf .rendered
mkdir -p "$OUT" "$TMP"

# Placeholders instead of values that Terraform passes at runtime.
runtime() { # runtime <profile>
  local sandbox=false
  [[ "$1" != sandbox ]] || sandbox=true
  cat <<YAML
repoURL: https://github.com/example/repo.git
targetRevision: main
cluster:
  name: test-$1
  profile: $1
  region: us-east-1
  accountId: "111122223333"
  vpcId: vpc-00000000000000000
  domain: example.com
  nodeRole: test-node
  nodePublicIp: $sandbox
  amiAlias: al2023@v20261220
  logGroup: /aws/eks/test/containers
  backupBucket: test-backup
  secretsPathPrefix: test-$1
features:
  ebs_csi: true
  aws_load_balancer_controller: true
  external_dns: true
  external_secrets: true
  monitoring: true
  fluent_bit: true
  kyverno: true
  velero: true
  robusta: $sandbox
  holmesgpt: $sandbox
  chaos_mesh: $sandbox
  sample_workloads: true
YAML
}

log "helm lint"
helm lint --quiet gitops/apps modules/platform/charts/root-app gitops/charts/platform-config gitops/charts/sample-workloads
helm lint --quiet gitops/charts/karpenter-nodes --set clusterName=test,nodeRole=test,amiAlias=al2023@v20261220

for profile in sandbox production; do
  log "render $profile"
  runtime "$profile" >"$TMP/$profile.yaml"
  helm template apps gitops/apps -n argocd -f "$TMP/$profile.yaml" >"$OUT/$profile-apps.yaml"

  # Name, namespace, chart source and inline values of every Application.
  python3 - "$OUT/$profile-apps.yaml" "$TMP" "$profile" <<'PY' >"$TMP/$profile.list"
import pathlib, sys, yaml
apps, out, profile = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3]
for app in filter(None, yaml.safe_load_all(open(apps))):
    name, src = app["metadata"]["name"], app["spec"]["sources"][0]
    if "helm" not in src:
        continue
    (out / f"{profile}-{name}.yaml").write_text(yaml.safe_dump(src["helm"].get("valuesObject", {})))
    print(name, app["spec"]["destination"]["namespace"], src.get("path", "-"), src["repoURL"], src.get("chart", "-"), src["targetRevision"], sep="|")
PY

  while IFS='|' read -r name namespace path repo chart version; do
    args=(--namespace "$namespace" --kube-version 1.36.0 --include-crds)
    for f in "gitops/values/$name.yaml" "gitops/values/$name.$profile.yaml" "$TMP/$profile-$name.yaml"; do
      [[ ! -f "$f" ]] || args+=(-f "$f")
    done
    if [[ "$path" != - ]]; then
      helm template "$name" "$path" "${args[@]}" >"$OUT/$profile-$name.yaml"
    else
      helm template "$name" "$chart" --repo "$repo" --version "$version" "${args[@]}" >"$OUT/$profile-$name.yaml"
    fi
    ok "$name"
  done <"$TMP/$profile.list"
done

log "kubeconform"
# ClusterSecretStore is skipped: kubeconform does not load its upstream schema. Chaos Mesh is missing
# from the public catalog, its schemas are in tests/schemas.
kubeconform -strict -summary -kubernetes-version 1.36.0 \
  -skip CustomResourceDefinition,ClusterSecretStore \
  -schema-location default \
  -schema-location 'tests/schemas/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' \
  -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' \
  "$OUT" chaos/experiments examples
