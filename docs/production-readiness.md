# Production readiness

Tick an item only when there is evidence: a link to a run or the output of a command.

## Implemented and verified without AWS

- [x] Modules pass validate and tests with mocked providers
- [x] All units of the three environments can be planned with mocked providers and the real profile values
- [x] All charts render with our values and match the schemas of Kubernetes 1.36 and the CRDs
- [x] tflint, Trivy, shellcheck and actionlint report no errors

The first checks used OpenTofu 1.13. CI then repeated validate, tests and rendering with Terraform 1.17 and Helm 4, and Trivy also
scanned the code of the upstream modules: [PR #1](https://github.com/c13/eks/pull/1).

## Before the first deployment

- [ ] `make lock`, lock files in Git
- [ ] `make check` passes with Terraform 1.17
- [ ] The compromised password has been [changed](secrets.md)

## Sandbox

- [ ] `make deploy` from scratch finishes without manual steps
- [ ] A repeated `make plan` shows no changes
- [ ] `make test` passes
- [ ] `make chaos-test` passes, including `spot-interruption`
- [ ] `make destroy` leaves no resources
- [ ] `sandbox-ttl` has deleted an expired cluster
- [ ] Actual costs have been compared with the [estimate](costs.md)

## Staging

- [ ] EKS addon versions are pinned
- [ ] Deployed through CI on a runner inside the VPC
- [ ] Prometheus and Alertmanager run with volumes in two AZs
- [ ] A test alert has arrived in Slack, a missing Watchdog has been noticed
- [ ] A restore from Velero has been done, RTO measured
- [ ] Upgrade and rollback have been tested with the runbooks
- [ ] Loss of one AZ: critical components keep working and the remaining capacity is sufficient

## Production

- [ ] Separate AWS account
- [ ] Required reviewers for `prod`
- [ ] `GITOPS_REVISION` points to a tag, not to `main`
- [ ] On-call engineers know the runbooks and have access
- [ ] Budgets are configured
