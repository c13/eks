# Upgrade

The order is always the same: sandbox, then staging, then prod. Between them run `make test` and observe for at least a day.
Before prod, create a backup: `velero backup create before-upgrade --wait`.

## Kubernetes

The control plane can be upgraded only one minor version at a time, and **Terraform cannot roll it back**.

1. Read the [EKS release notes](https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions.html) and the list of removed
   APIs. Check the Upgrade insights tab in the EKS console.
2. Check the [Karpenter compatibility](https://karpenter.sh/docs/upgrading/compatibility/). If a newer version is needed, upgrade
   Karpenter first.
3. Change `kubernetes`, `ami_kubelet` and `ami_release` in `live/_versions.hcl`: the AMI release must contain the new version.
   Change `1.36.0` in `tests/manifests.sh`.
4. Run `make addon-versions ENV=<env>` and paste the new addon versions.
5. Run `make plan`: the cluster must be updated in place, not replaced. Then run `make deploy`.
6. Karpenter replaces its nodes itself within the disruption budgets. Watch it with `kubectl get nodeclaims -w`.

## AMI

Take `ami_release` and `ami_kubelet` from the same [release](https://github.com/awslabs/amazon-eks-ami/releases) that is not marked as a
prerelease. Do this at least once a month for security fixes. Rollback: restore the previous values.

## Karpenter

Read the [upgrade guide](https://karpenter.sh/docs/upgrading/upgrade-guide/) and change `karpenter` in `live/_versions.hcl`. The same
apply updates the CRDs before the controller. Check that both EKS modules in `modules/cluster` have the same version: the IAM policy
for Karpenter comes from there.

## Argo CD components

Change the version in `gitops/apps/values.yaml` and run `make manifests`. These versions belong together:

- AWS Load Balancer Controller and the Gateway API CRDs: the LBC documentation names the version;
- Velero and `velero-plugin-for-aws`: see the table in the plugin README;
- `kyverno` and `kyverno-policies`: always the same version.

kube-prometheus-stack often releases major versions, read UPGRADE.md of the chart. Rollback: `git revert` and push.

## Terraform providers and modules

Change the version, then run `make lock` and `make check`. Look for `must be replaced` in the plan: it must not appear for the cluster,
the node group or the VPC.
