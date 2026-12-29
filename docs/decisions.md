# Decision log

Architectural and operational decisions of the project: what was chosen, why, and what it costs us.

**Statuses**
- `Accepted`: in force, the code must match it.
- `Proposed`: a reasoned recommendation, not implemented yet.
- `Open`: needs an answer from the project owner.
- `Superseded by ADR-NNN`: kept for history.

**Rules:** an entry is written before the implementation and committed together with the code. Numbers are never reused.
An accepted decision is not edited but replaced by a new entry. Secret values are never written here.

| ADR | Decision | Status | Date |
|---|---|---|---|
| [001](#adr-001) | `CLAUDE.md` is local, decisions are kept in Git | Accepted | 2026-12-28 |
| [002](#adr-002) | One set of stacks, environments defined by tfvars | Superseded by ADR-016 and ADR-017 | 2026-12-28 |
| [003](#adr-003) | No Terragrunt | Superseded by ADR-016 | 2026-12-28 |
| [004](#adr-004) | S3 backend with native locking | Accepted | 2026-12-28 |
| [005](#adr-005) | Pinned versions and lock files in Git | Accepted | 2026-12-28 |
| [006](#adr-006) | Kubernetes 1.36 as the target version | Accepted | 2026-12-28 |
| [007](#adr-007) | Drop eks-blueprints-addons | Accepted | 2026-12-28 |
| [008](#adr-008) | Karpenter only, no Cluster Autoscaler | Accepted | 2026-12-28 |
| [009](#adr-009) | Custom resources in local Helm charts | Superseded by ADR-018 | 2026-12-28 |
| [010](#adr-010) | EKS Pod Identity instead of IRSA | Accepted | 2026-12-28 |
| [011](#adr-011) | AL2023 for all nodes | Accepted | 2026-12-28 |
| [012](#adr-012) | Gateway API and AWS LBC instead of ingress-nginx | Accepted | 2026-12-28 |
| [013](#adr-013) | Secrets Manager and External Secrets Operator | Accepted | 2026-12-28 |
| [014](#adr-014) | Deploy from scratch, no cluster migration | Accepted | 2026-12-28 |
| [015](#adr-015) | AWS account model, domains and region | Open | 2026-12-28 |
| [016](#adr-016) | Terragrunt for environments, dependencies and state | Accepted | 2026-12-28 |
| [017](#adr-017) | Two profiles and three environments | Accepted | 2026-12-28 |
| [018](#adr-018) | Terraform installs the foundation, Argo CD the rest | Accepted | 2026-12-28 |
| [019](#adr-019) | Sandbox without a NAT Gateway | Accepted | 2026-12-28 |
| [020](#adr-020) | Account values come from environment variables | Accepted | 2026-12-28 |
| [021](#adr-021) | Not always the latest versions | Accepted | 2026-12-28 |
| [022](#adr-022) | Production cannot be planned without EKS addon versions | Accepted | 2026-12-28 |
| [023](#adr-023) | Karpenter in sandbox runs on Spot | Accepted | 2026-12-28 |
| [024](#adr-024) | Separate CI roles and hidden Terraform output | Accepted | 2026-12-28 |
| [025](#adr-025) | What was not carried over from the old code | Accepted | 2026-12-28 |
| [026](#adr-026) | Scripts run on the stock bash and make of macOS | Accepted | 2026-12-28 |
| [027](#adr-027) | Outbound traffic of nodes is not restricted | Accepted | 2026-12-29 |

---

<a id="adr-001"></a>
## ADR-001. `CLAUDE.md` is local, decisions are kept in Git
**Status:** Accepted · 2026-12-28

- **Context:** the AI assistant needs permanent instructions, and everybody needs access to the history of decisions.
- **Decision:** `CLAUDE.md` is in the repository root and listed in `.gitignore`. Decisions are written to this file, which is tracked.
- **Why:** the instructions belong to one workstation, while the reasons for decisions matter to everyone who reads the code.
- **Consequences:** a fresh clone has no `CLAUDE.md`, and Git holds no backup of it.

<a id="adr-002"></a>
## ADR-002. One set of stacks, environments defined by tfvars
**Status:** Superseded by ADR-016 and ADR-017 · 2026-12-28

- **Context:** VPC, EKS, addons and ECR share one state. The Helm provider depends on a cluster that does not exist yet, which is why
  the README asks for `-target`. We need dev, staging and prod.
- **Decision:** the root modules `account`, `network`, `cluster`, `addons` and `observability` exist once in `stacks/`. The differences
  between environments are in `environments/<env>/`: `backend.hcl` and `<stack>.tfvars`.
- **Why:** when `addons` is planned the cluster already exists, so `-target` is not needed. A mistake in monitoring does not touch the
  network state. A single code base guarantees that prod gets what was tested in staging.
- **Alternatives:** separate root modules in every `environments/<env>/` lead to duplication and drift. Terraform workspaces share one
  backend and its access rights, which isolates prod less.
- **Consequences:** the backend of one environment can be combined with the tfvars of another by mistake. This needs a wrapper with a
  single `ENV` parameter and an account ID check (`allowed_account_ids` in the provider).

<a id="adr-003"></a>
## ADR-003. No Terragrunt
**Status:** Superseded by ADR-016 · 2026-12-28

- **Context:** Terragrunt removes duplicated backend configuration and manages the order of runs.
- **Decision:** do not use it.
- **Why:** ADR-002 already removes the duplication, `-backend-config` configures the backend, and CI defines the order of five stacks. The
  benefit does not justify another tool with its own upgrade cycle.
- **When to revisit:** more than three environments, several regions or more than ten stacks.

<a id="adr-004"></a>
## ADR-004. S3 backend with native locking
**Status:** Accepted · 2026-12-28 (task requirement)

- **Context:** no backend is configured and the state is local: no locking, no history, no shared access.
- **Decision:** S3 with encryption, versioning and `use_lockfile = true`. Key: `<env>/<stack>/terraform.tfstate`. `bootstrap/` creates the
  bucket.
- **Why:** `dynamodb_table` is deprecated and a separate table is no longer needed. Versioning makes it possible to restore an earlier
  state.
- **Consequences:** the roles need `GetObject`, `PutObject` and `DeleteObject` on `*.tflock`. The state of `bootstrap/` itself is local at
  first and is then moved to the new bucket.
- **Source:** [Terraform S3 backend](https://developer.hashicorp.com/terraform/language/backend/s3)

<a id="adr-005"></a>
## ADR-005. Pinned versions and lock files in Git
**Status:** Accepted · 2026-12-28 (task requirement)

- **Context:** providers have only lower bounds, `.terraform.lock.hcl` is in `.gitignore`, addons use `most_recent`. The same commit
  produces different infrastructure on different days.
- **Decision:** exact versions of modules, charts, EKS addons and the AMI. Providers use `~>` with a lock file in Git.
- **Why:** an update must be a separate change with a plan and a review, not a side effect of `init`.
- **Consequences:** updates do not arrive on their own, a regular process is needed. In EKS module v21, `most_recent` and
  `use_latest_ami_release_version` must be turned off explicitly: both default to `true`.

<a id="adr-006"></a>
## ADR-006. Kubernetes 1.36 as the target version
**Status:** Accepted · 2026-12-28

- **Context:** the code uses 1.30, which is in neither standard nor extended support. Standard support currently covers 1.35, 1.36 and
  1.37.
- **Decision:** 1.36.
- **Why:** its standard support lasts until 2 August 2027. For 1.35 it ends as early as 27 March 2027. Version 1.37 reached EKS on
  1 October 2026, and the compatibility of all addons with it has not been verified.
- **Consequences:** Karpenter must be at least 1.13. An existing cluster is upgraded one minor version at a time (see ADR-014).
- **To verify:** EKS addon versions for 1.36 with `aws eks describe-addon-versions` (needs AWS access).
- **Sources:** [EKS versions](https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions.html),
  [Karpenter compatibility](https://karpenter.sh/docs/upgrading/compatibility/)

<a id="adr-007"></a>
## ADR-007. Drop eks-blueprints-addons
**Status:** Accepted · 2026-12-28

- **Context:** `aws-ia/eks-blueprints-addons` 1.16.3 installs all addons. The module is maintained: 1.25.0 is compatible with Helm
  provider v3, so an upgrade would be possible.
- **Decision:** replace it with explicit `helm_release` resources, EKS addons and `terraform-aws-modules/eks-pod-identity`.
- **Why:** module 1.25.0 does not support Pod Identity, which contradicts ADR-010. The module puts independent components into one call,
  which makes it awkward to split them by state (ADR-002).
- **Alternative:** upgrade to 1.25.0 and stay with IRSA. Less work and less risk when a live cluster has to be migrated.
- **Consequences:** the addresses of all releases and IAM roles change, `removed` and `import` blocks are needed.

<a id="adr-008"></a>
## ADR-008. Karpenter only, no Cluster Autoscaler
**Status:** Accepted · 2026-12-28

- **Context:** both are installed. Both react to the same Pending pods and may add unnecessary nodes.
- **Decision:** remove Cluster Autoscaler. The system managed node group has a fixed size, uses On-Demand and spans several AZs. Karpenter
  scales everything else.
- **Why:** the system load is predictable and does not need an autoscaler. Karpenter must not run on nodes that it manages: it could
  delete the node it runs on.
- **Consequences:** when the number of addons grows, the group is resized manually. An alert on insufficient resources is needed.

<a id="adr-009"></a>
## ADR-009. Custom resources in local Helm charts
**Status:** Superseded by ADR-018 · 2026-12-28

- **Context:** the community provider `alekc/kubectl` applies NodePool and EC2NodeClass.
- **Decision:** put NodePool, EC2NodeClass and Gateway into small charts in `charts/` and install them with `helm_release` after the chart
  with the CRDs. Remove the `kubectl` provider.
- **Why:** `kubernetes_manifest` needs the CRDs at plan time, so the first run fails. Helm checks them during installation. The same charts
  go through `helm lint` and `kubeconform` in CI, which would have caught the current mistake with `limits`.
- **Consequences:** the plan shows changed values, not the resulting manifest.

<a id="adr-010"></a>
## ADR-010. EKS Pod Identity instead of IRSA
**Status:** Accepted · 2026-12-28

- **Decision:** Pod Identity for Karpenter, LBC, ExternalDNS, EBS CSI, Fluent Bit and ESO. Keep IRSA only where a component does not
  support Pod Identity.
- **Why:** the trust policy is not tied to the OIDC provider of the cluster, so a role survives the recreation of the cluster. The Karpenter
  submodule in EKS module v21 has removed IRSA support.
- **Consequences:** the `eks-pod-identity-agent` addon is mandatory and becomes critical. In a migration the association is created first,
  then the pods are restarted, and only then the old role is deleted.

<a id="adr-011"></a>
## ADR-011. AL2023 for all nodes
**Status:** Accepted · 2026-12-28

- **Context:** the managed node group and Karpenter use AL2, Karpenter even through `al2@latest`.
- **Decision:** AL2023 with a pinned AMI version. The same version goes through dev and staging first.
- **Why:** Karpenter advises against `latest` in production: a new AMI immediately triggers the replacement of nodes. AL2023 is closer to
  AL2 for debugging and accepts any kubelet setting, while Bottlerocket is limited to a fixed list.
- **Alternative:** Bottlerocket is more secure (minimal OS, read-only root). Return to it if compliance requires hardened nodes.
- **Source:** [Karpenter NodeClasses](https://karpenter.sh/docs/concepts/nodeclasses/)

<a id="adr-012"></a>
## ADR-012. Gateway API and AWS LBC instead of ingress-nginx
**Status:** Accepted · 2026-12-28

- **Context:** ingress-nginx was retired in March 2026 and receives no more security fixes. Nothing in the repository uses it: Grafana goes
  through an ALB, the other Ingresses are disabled.
- **Decision:** remove ingress-nginx. External traffic uses Gateway API, implemented by AWS Load Balancer Controller.
- **Why:** LBC is already installed, no new controller is needed. Its Gateway API support has been GA since v3.0.0, and the Ingress API is no
  longer developed.
- **Consequences:** the CRDs of Gateway API and LBC are updated before the controller, their versions belong together.
- **Check before removal:** whether the live cluster has Ingresses of class `nginx` that are not in this repository.
- **Sources:** [retirement](https://kubernetes.io/blog/2025/11/11/ingress-nginx-retirement/),
  [LBC Gateway API](https://kubernetes-sigs.github.io/aws-load-balancer-controller/latest/guide/gateway/gateway/)

<a id="adr-013"></a>
## ADR-013. Secrets Manager and External Secrets Operator
**Status:** Accepted · 2026-12-28

- **Context:** the Grafana administrator password is in the values and in the Git history. The Docker token ends up in the state.
- **Decision:** keep values in AWS Secrets Manager. ESO creates the Kubernetes Secrets for Grafana and Alertmanager. Terraform creates the
  secret and passes its value as a write-only argument. Treat the Grafana password as compromised.
- **Why:** write-only values appear in neither the plan nor the state. ESO is justified because there are at least two consumers and
  rotation must work without editing values.
- **Consequences:** Terraform 1.11 or newer is required. ESO becomes a dependency of monitoring and is installed before it.
- **Action for the owner:** change the Grafana password everywhere it was used. Removing it from the code does not make it safe.

<a id="adr-014"></a>
## ADR-014. Deploy from scratch, no cluster migration
**Status:** Accepted · 2026-12-28 (answer of the project owner)

- **Context:** it was open whether to upgrade the cluster in place, build a new one next to it, or start from scratch. The owner confirmed
  that there is no cluster.
- **Decision:** a new cluster directly on the target version. The code in `cluster/` is replaced, not migrated.
- **Why:** there is nothing to migrate. Six consecutive upgrades from 1.30, `removed` and `import` for the addons and a transition period
  with `aws-auth` are not needed.
- **Consequences:** names and CIDRs can be chosen anew. ADR-007 and ADR-010 become cheaper: their notes about moving releases and roles no
  longer apply.
- **Left to verify:** whether the resources of `main/` exist (CloudTrail and the bucket with logs).

<a id="adr-015"></a>
## ADR-015. AWS account model, domains and region
**Status:** Open · 2026-12-28

- **Question:** one AWS account or one per environment? Which domains and which region for dev, staging and prod?
- **Recommendation:** at least a separate account for prod: it is the strongest boundary for IAM, quotas and mistakes.
- **Until answered:** the code supports both options. `environments/` contains explicit placeholders, and a deployment with them must fail
  validation.

<a id="adr-016"></a>
## ADR-016. Terragrunt for environments, dependencies and state
**Status:** Accepted · 2026-12-28 (task requirement) · supersedes ADR-003 and part of ADR-002

- **Context:** ADR-003 rejected Terragrunt. The final requirements for the repository explicitly ask for it.
- **Decision:** environments, dependencies and remote state are described in `live/`. Units: `network`, `cluster`, `platform`.
- **Why:** profiles were added to the three environments, and the sandbox must be created and deleted completely with one command. We would
  otherwise have to write the dependency order ourselves, including the reverse order for deletion.
- **Consequences:** one more tool with a pinned version. Before the first apply, the `plan` of dependent units is based on `mock_outputs` and
  does not show everything.
- **Still in force:** the S3 backend and native locking from ADR-004.

<a id="adr-017"></a>
## ADR-017. Two profiles and three environments
**Status:** Accepted · 2026-12-28 · supersedes part of ADR-002

- **Context:** the original task asks for dev, staging and prod, the final requirements describe the profiles sandbox and production.
- **Decision:** a profile sets the defaults, an environment applies them. `sandbox` plays the role of dev and is the default. `staging` and
  `prod` use the `production` profile.
- **Why:** a staging with a different topology does not prove that prod is ready. A separate dev would duplicate the sandbox.
- **Consequences:** staging costs almost as much as prod. It should be started for a verification and deleted afterwards.
- **Two AZs in production** are a requirement. When one AZ is lost, half of the capacity remains, and it must be sufficient for the critical
  components. A third AZ can be added with a parameter.

<a id="adr-018"></a>
## ADR-018. Terraform installs the foundation, Argo CD the rest
**Status:** Accepted · 2026-12-28 · supersedes ADR-009

- **Context:** infrastructure must be separated from addons, and platform components must be managed with GitOps.
- **Decision:** Terraform installs AWS-managed addons, IAM, Karpenter and Argo CD. Argo CD installs the rest from `gitops/`, including
  NodePool and EC2NodeClass. The `alekc/kubectl` provider is removed.
- **Why:** Argo CD needs nodes, and Karpenter creates them, so Karpenter cannot depend on Argo CD. Sync waves solve the order of CRDs, and
  drift from Git is visible at once.
- **Consequences:** values from Terraform (role names, the SQS queue) must be passed to GitOps. Before a cluster is deleted, the Argo CD
  applications must be deleted first, otherwise ALBs and EBS volumes are left behind.

<a id="adr-019"></a>
## ADR-019. Sandbox without a NAT Gateway
**Status:** Accepted · 2026-12-28

- **Context:** a NAT Gateway is billed by the hour even when the cluster is empty.
- **Decision:** sandbox nodes are in public subnets with public IPs and without inbound rules from the internet.
- **Why:** outbound access to registries and AWS APIs works without NAT and without a set of paid interface endpoints.
- **Alternatives:** a NAT instance is cheaper than a NAT Gateway but has to be maintained. A fully private setup needs several interface
  endpoints and an image mirror.
- **Consequences:** every public IPv4 address is billed, so with many nodes the advantage disappears. Security groups are the only
  protection. This option is forbidden for production.

<a id="adr-020"></a>
## ADR-020. Account values come from environment variables
**Status:** Accepted · 2026-12-28

- **Context:** the account ID, region, domain and allowed CIDRs must not be in the code, and the repository is public.
- **Decision:** `.env` locally (listed in `.gitignore`), GitHub Environment variables in CI. `env.hcl` contains only the profile, the VPC CIDR
  and the list of components.
- **Why:** the same code works for any account, and a new user edits a single file.
- **Consequences:** there are two sources of settings. The account check in the scripts and `allowed_account_ids` in the provider catch
  mistakes.
- ADR-015 no longer blocks development: both shared and separate accounts are supported.

<a id="adr-021"></a>
## ADR-021. Not always the latest versions
**Status:** Accepted · 2026-12-28

- **Decision and reasons:**
  - Gateway API CRDs v1.6.0, not 1.7.1: AWS LBC 3.8 is built and documented for v1.6.0.
  - `velero-plugin-for-aws` 1.14.5, not 1.15.0: the 1.15 branch is for Velero 1.19, and the chart installs 1.18.
  - External Secrets 2.15.0, not 3.0.0: the major version was released on 18 December 2026 and has no advantage for us.
  - AMI 20261220, not 20261225: the latest release is marked as a prerelease.
- **Consequences:** Renovate will propose these updates. The upgrade runbook lists the components that belong together.

<a id="adr-022"></a>
## ADR-022. Production cannot be planned without EKS addon versions
**Status:** Accepted · 2026-12-28

- **Context:** the available addon versions can be found only through the AWS API. Without them AWS uses its own default version, which
  changes over time.
- **Decision:** in production a missing version stops `plan`. In sandbox it is allowed.
- **Why:** a new user starts a sandbox without extra steps, and production stays reproducible.
- **Alternative:** write down assumed versions. Rejected: the mistake would appear in the middle of a deployment.

<a id="adr-023"></a>
## ADR-023. Karpenter in sandbox runs on Spot
**Status:** Accepted · 2026-12-28

- **Context:** the requirements ask for both the lowest price and the availability of Karpenter.
- **Decision:** one Spot node of six interchangeable types in sandbox, two On-Demand nodes in different AZs in production.
- **Consequences:** after an interruption the sandbox creates no new nodes for a few minutes. Pods running on other nodes are not affected.
- **Alternative:** On-Demand for the system node adds about $30 per month. It is a change of one line, `capacity_type`.

<a id="adr-024"></a>
## ADR-024. Separate CI roles and hidden Terraform output
**Status:** Accepted · 2026-12-28

- **Context:** the repository is public: anybody can open a pull request, and everybody can see the logs.
- **Decision:** the plan role can only read, the apply role is available only through a GitHub Environment. The logs contain resource
  addresses and totals. Forks have no access to AWS.
- **Consequences:** the detailed plan has to be viewed locally with `make plan`. The `platform` unit is not planned in pull requests: hosted
  runners cannot reach the Kubernetes API.
- **Open question:** this code does not create the runner inside the VPC for staging and prod.

<a id="adr-025"></a>
## ADR-025. What was not carried over from the old code
**Status:** Accepted · 2026-12-28

- **Publishing Grafana through an ALB and the ACM certificate.** Port-forward is sufficient: no public entry point and no ALB cost.
- **CloudTrail in CloudWatch Logs.** No alarm used these logs. The trail in S3 is kept.
- **Docker Hub cache.** It required a personal token although no component used it. The cache of public registries remains an option that is
  off by default.
- **ECR enhanced scanning.** The paid Amazon Inspector is replaced by basic scanning.
- **Instance categories `i` and `d`.** No component needs local disks.

<a id="adr-026"></a>
## ADR-026. Scripts run on the stock bash and make of macOS
**Status:** Accepted · 2026-12-28

- **Context:** macOS ships with bash 3.2 and GNU make 3.81. `tests/chaos.sh` used associative arrays from bash 4 and did not run on a Mac.
- **Decision:** scripts run with `/bin/bash` and use no bash 4 features. The Makefile does not rely on `.SHELLFLAGS`: make 3.81 does not know
  this variable.
- **Why:** a new user does not have to install a second bash, and the behaviour does not depend on the order of directories in `PATH`.
- **Alternative:** require bash 5 from Homebrew. The code would be shorter, but there would be an extra installation step and a confusing error
  for those who skip it.
- **Consequences:** no associative arrays and no `mapfile`. `make lint` enforces this, and CI has a job on macOS.

<a id="adr-027"></a>
## ADR-027. Outbound traffic of nodes is not restricted
**Status:** Accepted · 2026-12-29

- **Context:** in CI Trivy reported as CRITICAL a rule of the EKS module that allows nodes any outbound traffic.
- **Decision:** keep the rule and make an exception for this finding in that file only.
- **Why:** nodes pull images and call AWS APIs, and the addresses of these services change. A security group can filter only by IP, so such a
  list would break constantly.
- **Alternative:** AWS Network Firewall with filtering by domain. It is expensive and only needed for compliance requirements.
- **Consequences:** a compromised pod can send data out if its namespace has no NetworkPolicy that restricts egress. Such a policy is
  mandatory for sensitive applications.

---

## Template

```markdown
<a id="adr-NNN"></a>
## ADR-NNN. Title
**Status:** Proposed · YYYY-MM-DD

- **Context:** the problem and the constraints.
- **Decision:** what we do.
- **Why:** why it is better than the alternatives.
- **Alternatives:** what was rejected and for what reason.
- **Consequences:** what it costs and which risks appear.
- **Sources:** links to official documentation.
```
