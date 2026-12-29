# Configuration

## Where to change what

| What | Where |
|---|---|
| Personal values: account, region, CIDRs | `.env` locally, GitHub Environment variables in CI |
| Components of an environment | `features` in `live/<env>/env.hcl` |
| Differences between sandbox and production | `live/_profiles/*.hcl` |
| Versions of Kubernetes, AMI, Karpenter, Argo CD | `live/_versions.hcl` |
| Versions of all other charts | `gitops/apps/values.yaml` |
| Chart values | `gitops/values/` |

All `.env` variables are described in [`.env.example`](../.env.example). `AWS_ACCOUNT_ID` is checked on every run: with
credentials of another account no unit is executed.

## Components

Always installed: VPC CNI, CoreDNS, kube-proxy, Pod Identity Agent, Karpenter, Argo CD. Enable the rest like this:

```hcl
# live/sandbox/env.hcl
features = {
  external_secrets = true
  monitoring       = true
  sample_workloads = true
}
```

Then run `make deploy`. An invalid combination stops `plan` with an explanation.

| Feature | Component | Requires | In production |
|---|---|---|---|
| `ebs_csi` | EBS CSI Driver, StorageClass `gp3` | | yes |
| `aws_load_balancer_controller` | LBC and Gateway API CRDs | | yes |
| `external_dns` | ExternalDNS | LBC, `DOMAIN` with a Route 53 zone | no |
| `external_secrets` | External Secrets Operator | | yes |
| `monitoring` | Prometheus, Grafana, Alertmanager in production | `external_secrets`, in production also `ebs_csi` | yes |
| `fluent_bit` | Container logs in CloudWatch | | yes |
| `kyverno` | Kyverno and policies in Audit mode | | yes |
| `velero` | Backup to S3 | `ebs_csi` | yes |
| `robusta` | Robusta | `monitoring`, a secret | no |
| `holmesgpt` | HolmesGPT as part of Robusta | `robusta`, an LLM key | no |
| `chaos_mesh`, `fis` | Chaos engineering | sandbox only | forbidden |
| `sample_workloads` | Test service on amd64 and arm64 | | no |

Metrics Server is installed only in the production profile.

HolmesGPT sends data about the cluster (events, log fragments) to an external LLM provider. The model is set in
`gitops/values/robusta.yaml`.

## EKS addon versions

The production profile cannot be planned until the addon versions are pinned. They depend on the region and the Kubernetes
version, so only AWS can tell them:

```bash
make addon-versions   # paste the output into live/_versions.hcl
```

Sandbox uses the AWS default version when there is no pin.

## Staging and prod

1. Provide a separate set of variables. `CLUSTER_ADMIN_ARNS` is required. A separate AWS account is recommended.
2. Pin the addon versions.
3. The cluster API is private. Run `make deploy` from a network that can reach the VPC (VPN, bastion with Session Manager)
   or on a runner inside the VPC. The `network` and `cluster` units can be applied from anywhere, `platform` cannot.
4. After the deployment, set the secret values: [secrets.md](secrets.md).

## Publishing a service

See the ALB and Gateway API example in [`examples/gateway`](../examples/gateway/gateway.yaml). The ALB is billed for as long as
the Gateway exists.
