# What changed compared to the old structure

There was no cluster, so no state is migrated: the old code is deleted and the new code is deployed from scratch. The old code
remains in the Git history, its last commit is `f23ab9d`.

| Before | Now |
|---|---|
| `cluster/` with a single state | `modules/{network,cluster,platform}` and `live/<env>/` |
| `main/` | `modules/account`, `make deploy ENV=account` |
| `terraform apply -target=...` | `make deploy` |
| `testing.tfvars` | `.env` |
| `eks-blueprints-addons` | Karpenter and Argo CD from Terraform, the rest in `gitops/` |
| IRSA and `aws-auth` | Pod Identity and Access Entries |
| ingress-nginx | Gateway API with AWS Load Balancer Controller |
| Cluster Autoscaler and Karpenter | Karpenter only |
| Grafana behind a public ALB with a password in values | port-forward, password in Secrets Manager |
| ACM certificate for Grafana | Removed: Grafana is not published |
| CloudTrail logs in CloudWatch | S3 only: no alarm used them |
| Docker Hub cache with a token | Optional cache of public registries. Docker Hub images are pulled directly |
| `deploy/*.yaml` | `sample_workloads` |

Fixed bugs: `limits` and `kubelet` in the NodePool had no effect, the API did not accept `ON-DEMAND`, the StorageClass `standard-rwo`
does not exist in EKS, and Alertmanager sent notifications to a placeholder address.

If you find a resource created by the old code, do not delete it blindly. Attach a bucket with CloudTrail logs to the new state with an
`import` block.
