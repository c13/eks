#!/usr/bin/env bash
# Prints the `addons` map for live/_versions.hcl with the default version of every EKS addon for the
# Kubernetes version in use. Needs only eks:DescribeAddonVersions.
source "$(dirname "$0")/lib.sh"
require aws
: "${AWS_REGION:?set AWS_REGION in .env}"

k8s="$(sed -nE 's/^ *kubernetes *= *"([0-9.]+)".*/\1/p' "$ROOT/live/_versions.hcl")"
echo "  # EKS default versions for Kubernetes $k8s, $(date -u +%F)"
echo "  addons = {"
for addon in vpc-cni coredns kube-proxy eks-pod-identity-agent aws-ebs-csi-driver metrics-server; do
  version="$(aws eks describe-addon-versions --region "$AWS_REGION" --addon-name "$addon" --kubernetes-version "$k8s" \
    --query 'addons[0].addonVersions[?compatibilities[0].defaultVersion==`true`].addonVersion | [0]' --output text)"
  printf '    %-24s = "%s"\n' "$addon" "$version"
done
echo "  }"
