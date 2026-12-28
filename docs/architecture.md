# Architecture

## Layers

| Layer | Managed by | What it creates | Why it is separate |
|---|---|---|---|
| `network` | Terraform | VPC, subnets, NAT, S3 endpoint | Rarely changes, a mistake affects everything |
| `cluster` | Terraform | EKS, system nodes, EKS addons, IAM and queue for Karpenter | Needs no Kubernetes providers |
| `platform` | Terraform | Karpenter, Argo CD, Pod Identity, buckets, secrets | Needs a working Kubernetes API |
| addons | Argo CD | Everything else, from `gitops/` | Changes often, drift from Git is visible at once |
| `account` | Terraform | CloudTrail, Budgets, CI roles, ECR cache | Shared by the environments of one account |

Every unit has its own state and every environment has its own bucket. Terragrunt dependencies define the order, so
`-target` is not needed.

## Network

```mermaid
flowchart TB
  subgraph sb["sandbox: nodes in one AZ, no NAT"]
    I1((Internet)) <--> PUB["public subnet: nodes with public IPs, no inbound rules"]
    CP1["control plane ENIs in two AZs"]
  end
  subgraph pr["production: two AZs"]
    I2((Internet)) <--> NA["NAT, AZ a"] & NB["NAT, AZ b"]
    NA <--> PA["private subnet: nodes"]
    NB <--> PB["private subnet: nodes"]
  end
```

VPC CNI uses prefix delegation and assigns addresses in /28 blocks, so the node subnets are large: /19 in production and
/20 in sandbox. To add a third AZ, set `az_count = 3` and `node_az_count = 3`; the addresses for it are reserved.

## Compute

- **The system node group** (EKS managed) runs Karpenter, Argo CD and CoreDNS. In production it has two On-Demand nodes
  in different AZs with the `CriticalAddonsOnly` taint. In sandbox it is one Spot node without a taint.
- **Karpenter** creates all other nodes. The `spot` NodePool has the higher weight, `on-demand` is the fallback.
  Workloads that must not be interrupted select it with `nodeSelector: karpenter.sh/capacity-type: on-demand`.
- Both architectures are allowed. An image built only for amd64 must set `kubernetes.io/arch: amd64`, otherwise it may
  land on arm64.

**How Karpenter is bootstrapped.** It runs on the system node group, which it does not manage: otherwise it could delete
the node it runs on. Terraform installs it instead of Argo CD, because Argo CD and the addons need nodes themselves.
The affinity rules of the chart keep Karpenter off nodes that belong to a NodePool.

**What happens when a system node is lost.** In production the second replica continues in the other AZ. In sandbox
Karpenter is unavailable until the managed node group starts a replacement. Running nodes and pods are not affected, but
no new nodes are created during that time.

**Spot interruption.** EC2 gives two minutes of notice. EventBridge puts the event into SQS, Karpenter drains the node and
starts a replacement in advance. An application needs at least two replicas, a PDB and a fast shutdown.

## GitOps

Terraform creates the `root` Application and passes it the cluster name, IAM roles and the list of enabled components.
`root` renders `gitops/apps`, one Application per component. Sync waves define the order: nodes, then CRDs, controllers,
secrets and the StorageClass, then monitoring and the rest.

Values come from three sources, later ones win: `gitops/values/<name>.yaml`, `gitops/values/<name>.<profile>.yaml`, and
catalog values that are known only at deployment time.

An environment follows the revision in `GITOPS_REVISION`. Use a tag or a commit for staging and prod, so that changes do not
reach them at the same time as sandbox.
