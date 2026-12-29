# Costs

Estimate for `us-east-1` as of 2026-12-28, with 730 hours in a month. This is a calculation from list prices, not data from a
real bill. Traffic, requests, CloudWatch and taxes are not included.

## Idle sandbox

| Resource | Per hour | Per month |
|---|---|---|
| EKS control plane | $0.100 | $73.00 |
| 1 × t4g.large Spot | ~$0.026 | ~$19 |
| Public IPv4 | $0.005 | $3.65 |
| EBS gp3, 30 GB | $0.003 | $2.40 |
| **Total** | **~$0.13** | **~$98** |

Running it 8 hours a day on 22 working days costs about **$24 per month**. Nodes for tests add to the bill while they run;
Karpenter removes empty ones after about a minute.

## Production without application load

| Resource | Per hour | Per month |
|---|---|---|
| EKS control plane | $0.100 | $73 |
| 2 × m7g.large On-Demand, system nodes | $0.163 | $119 |
| 2 × NAT Gateway | $0.090 | $66 |
| 2 × public IPv4 for NAT | $0.010 | $7 |
| 2 × m7g.large for monitoring and addons, upper bound at On-Demand price | $0.163 | $119 |
| EBS: root volumes 160 GB, monitoring 104 GB | $0.029 | $21 |
| KMS key | $0.001 | $1 |
| **Total** | **~$0.56** | **~$406** |

Traffic through NAT adds $0.045 per GB. Staging costs the same, so run it only while you verify a change.

## What cannot be avoided

- **Control plane, $0.10 per hour.** You pay it even for an empty cluster. It cannot be stopped, only deleted.
- **Extended support, $0.60 instead of $0.10 per hour.** It starts when Kubernetes is not upgraded in time. For 1.36 that is
  2 August 2027.

## Where to save

| Measure | Effect |
|---|---|
| Delete the sandbox after work | The largest saving |
| Build images for arm64 | Graviton is cheaper than comparable x86 instances |
| Savings Plan for production system nodes | Worth it after a month of stable operation |
| Reduce control plane logs | `audit` is the largest one, but investigations need it |
| Watch traffic through NAT | S3 already uses the free gateway endpoint |

## Control

- The `limits` of every NodePool cap the number of nodes and therefore the bill. In sandbox that is 16 vCPU of Spot and 8 of
  On-Demand.
- `make deploy ENV=account` with `BUDGET_EMAIL` set creates an AWS Budget with notifications. It warns but does not stop
  resources.
- Resources carry the tags `Project` and `Environment`. To see them in Cost Explorer, activate these tags once:
  Billing → Cost allocation tags. Find Karpenter nodes by the tag `karpenter.sh/discovery`.
- At the end, `make destroy` checks that no nodes, NAT Gateways, Elastic IPs, volumes, snapshots, load balancers or log groups
  are left.

The state and CloudTrail buckets are kept on purpose after `destroy`. They cost cents.

**Sources:** [EKS](https://aws.amazon.com/eks/pricing/), [VPC](https://aws.amazon.com/vpc/pricing/),
[t4g.large](https://www.doit.com/compute/compute/aws/us-east-1/t4g.large) (Spot prices change constantly). The EBS and KMS prices
were not verified: $0.08 per GB and $1 per key per month.
