# Security

| Area | What is in place |
|---|---|
| Access of people and CI | EKS Access Entries, `aws-auth` is not used |
| Access of pods to AWS | EKS Pod Identity, a separate role per component |
| External Secrets | Can read only secrets with the prefix `<cluster>/` |
| IMDS | IMDSv2 only, hop limit 1: pods cannot get node credentials |
| API endpoint | Private in production. In sandbox it is open only for `API_ALLOWED_CIDRS`, `0.0.0.0/0` is rejected |
| Login to nodes | Session Manager, no SSH |
| Encryption | EBS, S3, state. Kubernetes Secrets: own KMS key in production, AWS owned key in sandbox |
| CI | OIDC without keys, separate plan and apply roles, the apply role cannot change itself |
| Web interfaces | Grafana and Argo CD are not published, access is through port-forward |
| Audit | CloudTrail in all regions, EKS audit log in production |

## Network inside the cluster

VPC CNI enforces NetworkPolicy. A policy works only where it exists: by default all traffic is allowed. Use
`gitops/charts/sample-workloads/templates/networkpolicy.yaml` as a starting point for your namespace: deny everything first,
then allow DNS and the connections you need. The platform components have no policies yet.

## Pod Security

The level is set by a label on the namespace of each component (`podSecurity` in the catalog). Only components that cannot work
without it are `privileged`: node-exporter, Fluent Bit, Chaos Mesh. Kyverno also reports violations but does not block them.
Use `restricted` for your own namespaces.

## Known trade-offs

- Outbound traffic of nodes is open ([ADR-027](decisions.md#adr-027)). Restrict egress with NetworkPolicy.
- Sandbox nodes have public IPs. Only a security group without inbound rules from the internet protects them.
- The `apply` role has `PowerUserAccess` and can manage policies in the account regardless of their name. This is acceptable for
  prod in its own account; in a shared account add a permissions boundary.
- HolmesGPT and Robusta have broad read access to the cluster. Enable them only in sandbox.
