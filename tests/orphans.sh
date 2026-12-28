#!/usr/bin/env bash
# Fails if billable resources of the environment are left after destroy.
source "$(dirname "$0")/../scripts/lib.sh"
require aws
check_account

found=0
check() {
  local what="$1" result
  shift
  result="$("$@" --region "$AWS_REGION" --output text)"
  if [[ -n "$result" && "$result" != None ]]; then
    found=1
    printf '  LEFT %s: %s\n' "$what" "$(tr '\n\t' '  ' <<<"$result")"
  else
    ok "no $what"
  fi
}

env_tags=("Name=tag:Project,Values=$PROJECT" "Name=tag:Environment,Values=$ENV")
cluster_tag="Name=tag:kubernetes.io/cluster/$CLUSTER,Values=owned"

log "looking for leftovers of $CLUSTER"
check "EKS cluster" aws eks list-clusters --query "clusters[?@=='$CLUSTER']"
check "Karpenter nodes" aws ec2 describe-instances \
  --filters "Name=tag:karpenter.sh/discovery,Values=$CLUSTER" Name=instance-state-name,Values=pending,running,stopping,stopped \
  --query 'Reservations[].Instances[].InstanceId'
check "system nodes" aws ec2 describe-instances \
  --filters "Name=tag:eks:cluster-name,Values=$CLUSTER" Name=instance-state-name,Values=pending,running,stopping,stopped \
  --query 'Reservations[].Instances[].InstanceId'
check "NAT Gateways" aws ec2 describe-nat-gateways --filter "${env_tags[@]}" Name=state,Values=pending,available --query 'NatGateways[].NatGatewayId'
check "Elastic IPs" aws ec2 describe-addresses --filters "${env_tags[@]}" --query 'Addresses[].AllocationId'
check "EBS volumes" aws ec2 describe-volumes --filters "$cluster_tag" --query 'Volumes[].VolumeId'
check "EBS snapshots" aws ec2 describe-snapshots --owner-ids self --filters "$cluster_tag" --query 'Snapshots[].SnapshotId'
check "load balancers" aws resourcegroupstaggingapi get-resources --resource-type-filters elasticloadbalancing:loadbalancer \
  --tag-filters "Key=elbv2.k8s.aws/cluster,Values=$CLUSTER" --query 'ResourceTagMappingList[].ResourceARN'
check "VPCs" aws ec2 describe-vpcs --filters "${env_tags[@]}" --query 'Vpcs[].VpcId'
check "log groups" aws logs describe-log-groups --log-group-name-prefix "/aws/eks/$CLUSTER/" --query 'logGroups[].logGroupName'

((found == 0)) || die "billable resources are left, delete them manually: docs/runbooks/troubleshooting.md"
ok "nothing is left"
