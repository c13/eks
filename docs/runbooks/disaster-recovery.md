# Rollback and recovery

## What is stored where

| Data | Where | How to restore |
|---|---|---|
| Infrastructure and addons | Git | `make deploy` |
| Terraform state | S3 with versioning | Previous version of the object |
| Kubernetes objects and application volumes | Velero: S3 and EBS snapshots | `velero restore` |
| Secrets | Secrets Manager, deletion is delayed by 30 days in production | `restore-secret` |
| Metrics | Prometheus volumes, 15 days | Not restored, this is acceptable |

**Targets, not verified:** RPO 24 hours (one backup a day at 02:00 UTC), RTO 2 hours. Measure them in a staging exercise.

The backup is in the same account and region. It does not protect against the loss of the region or a takeover of the account: that
needs a copy in another account.

## Rolling back a change

- **Addon:** `git revert` and push, Argo CD applies the previous version. If you cannot wait, disable auto-sync for `root` and for the
  application, then run `argocd app rollback`.
- **Terraform:** `git revert`, `make plan`, `make deploy`. This does not work for the control plane version.
- **AMI:** restore `ami_release` in `live/_versions.hcl`.

## Damaged state

1. Stop all runs.
2. Save the current version with `terragrunt state pull > broken.tfstate` in the unit directory. It contains sensitive data, do not
   commit it.
3. Find a working version: `aws s3api list-object-versions --bucket <bucket> --prefix <env>/<unit>/`.
4. Download it with `get-object --version-id` and check the content.
5. Restore it with `terragrunt state push`. If the command asks for `-force`, find out why first.
6. `make plan` must not propose to create resources that already exist.

## Lost cluster

1. Check the backup: `aws s3 ls s3://<cluster>-velero-<account>/backups/`.
2. Run `make plan ENV=prod`, then `make deploy ENV=prod`. The backup bucket belongs to the `platform` unit and stays in place.
3. Wait until all Argo CD applications are Healthy.
4. Run `velero restore create --from-backup <name> --include-namespaces <applications>`.
5. Run `make test ENV=prod`, then check the applications.

## Lost AZ

Production continues in the remaining zone. An EBS volume belongs to one AZ, so a pod with a volume in the lost zone waits until the
zone is back. Prometheus and Alertmanager have a second replica in the other zone. To keep new nodes out of the broken zone,
temporarily remove the tag `karpenter.sh/discovery` from its subnet.

## Deleting staging and prod

```bash
aws eks update-cluster-config --name <cluster> --no-deletion-protection
make destroy ENV=staging CONFIRM_DESTROY=<cluster>
```

The Velero bucket is not deleted while it contains data, and the command ends with an error. This is a safeguard: delete the backup
separately and deliberately.
