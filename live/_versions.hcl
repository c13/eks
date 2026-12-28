# Versions that are promoted together through sandbox, staging and prod.
locals {
  kubernetes = "1.36"

  # https://github.com/awslabs/amazon-eks-ami/releases
  ami_release = "20261220"
  ami_kubelet = "1.36.8"

  karpenter = "1.16.0"
  argocd    = "10.20.14"

  # Fill with `scripts/addon-versions.sh`. The production profile refuses to plan without pins,
  # sandbox falls back to the AWS default version.
  addons = {}
}
