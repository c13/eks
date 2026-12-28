# Troubleshooting

Start with `make test`: it names the broken layer. To connect: `make kubeconfig ENV=<env>`.

## Deployment

| Symptom | Cause | What to do |
|---|---|---|
| `credentials belong to account ...` | Wrong AWS profile | Run `aws sts get-caller-identity`, switch the profile |
| `has no revision` | The branch is not pushed | Push it or change `GITOPS_REVISION` |
| `Pin these EKS addons` | Production without addon versions | `make addon-versions` |
| Timeout when connecting to the API | Your IP has changed | Update `API_ALLOWED_CIDRS`, run `make deploy` |
| Timeout in `platform` for staging and prod | The API is private | Run it from a network that can reach the VPC |
| `Error acquiring the state lock` | A previous run was interrupted | Make sure nobody else is working, then `terragrunt force-unlock <ID>` |
| `ResourceInUseException` for an access entry | The ARN of the creator is repeated in `CLUSTER_ADMIN_ARNS` | Remove it |

## Pending pods

```bash
kubectl describe pod <pod>
kubectl -n kube-system logs deploy/karpenter --tail=50
kubectl get nodepools,nodeclaims
```

| Message | Cause |
|---|---|
| `exceed limits for nodepool` | The limit is reached, see `gitops/values/karpenter-nodes.<profile>.yaml` |
| `no instance type satisfied` | The request is too large or the nodeSelector cannot be satisfied |
| `InsufficientInstanceCapacity` | No Spot capacity, Karpenter tries other types and On-Demand |
| `AWSServiceRoleForEC2Spot` | The service-linked role is missing, run `scripts/preflight.sh` |
| PVC is Pending | `ebs_csi` is disabled or the StorageClass is wrong |

`exec format error` in a container: the image was not built for the architecture of the node. Build a multi-arch image or set
`kubernetes.io/arch`.

## Argo CD

`make argocd` opens the interface, which shows the reason. From a terminal:

```bash
kubectl -n argocd get applications
kubectl -n argocd describe application <name>
```

The next sync wave waits until the previous one is Healthy, so fix the earliest broken application.

## A pod has no access to AWS

Pod Identity provides credentials only when a pod starts. If the association was created later, restart the Deployment.
To check: `aws eks list-pod-identity-associations --cluster-name <cluster>`. The namespace and the service account name must match
exactly.

## Resources are left after destroy

`tests/orphans.sh` lists them. The usual cause is that the cluster was deleted before the controllers removed their resources. Delete
them in this order: load balancers, instances, volumes and snapshots, NAT Gateways and Elastic IPs, VPC. Check the tags first. A VPC
cannot be deleted while it has network interfaces.
