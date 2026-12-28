# EKS platform

Amazon EKS built with Terraform, Terragrunt and Argo CD. It has two profiles: a cheap `sandbox` for experiments
(Robusta, HolmesGPT, chaos engineering) and a highly available `production`.

> **Status:** the code has passed static checks and tests with mocked providers. It has not been deployed to a real
> AWS account yet. Do not treat it as production ready before it has been verified in staging:
> [checklist](docs/production-readiness.md).

```mermaid
flowchart LR
  subgraph tf["Terraform + Terragrunt (live/)"]
    N[network] --> C[cluster] --> P[platform]
  end
  subgraph eks["EKS"]
    K[Karpenter]
    A[Argo CD]
    X[Addons and NodePools]
  end
  P --> K
  P --> A
  G[("Git: gitops/")] --> A --> X
  K --> S[Spot nodes]
  K --> O[On-Demand nodes]
```

More: [architecture](docs/architecture.md), [why it is built this way](docs/decisions.md).

## Quick start: sandbox

**You need** an AWS account with administrator access, macOS or Linux, and [mise](https://mise.jdx.dev), which installs
Terraform, Terragrunt, kubectl and the other tools in the versions from `mise.toml`. The bash and make that ship with
macOS are sufficient.

```bash
mise install
cp .env.example .env      # fill in the "required" section
make deploy               # about 20 minutes, creates billable resources
make test                 # smoke and integration tests
make destroy              # deletes everything and checks that nothing is left
```

- Argo CD reads the configuration from GitHub, not from your disk. The branch in `GITOPS_REVISION` must be pushed,
  otherwise `make deploy` stops at the preflight check.
- An idle sandbox costs about **$0.13 per hour**. The control plane takes $0.10 of that, and the only way to avoid it is
  to delete the cluster. [Calculation](docs/costs.md).
- A sandbox expires after 8 hours. The `sandbox-ttl` workflow deletes it if you have [enabled it](docs/ci-cd.md).
  Without CI, delete the cluster yourself.

## Commands

| Command | What it does |
|---|---|
| `make plan` | Shows changes |
| `make deploy` | Creates or updates an environment |
| `make test` | Smoke and integration tests |
| `make chaos-test` | Chaos experiments, sandbox only |
| `make destroy` | Deletes an environment and looks for leftover billable resources |
| `make extend HOURS=4` | Extends the life of the sandbox |
| `make check` | All static checks, no AWS access needed |
| `make argocd`, `make grafana` | Open the web interfaces through port-forward |

The default is `ENV=sandbox`. Other values: `staging`, `prod`, `account`.

## Structure

```
live/         Terragrunt environments: _profiles, _units, _versions.hcl, sandbox, staging, prod, account
modules/      root modules: network, cluster, platform, account
gitops/       Argo CD: apps (component catalog), values, our own charts
chaos/        Chaos Mesh experiments
tests/        smoke, integration, chaos, leftover resources, manifest validation
scripts/      what the Makefile calls
examples/     publishing a service with Gateway API
docs/         documentation and the decision log
```

## Documentation

- [Architecture](docs/architecture.md) · [Configuration and addons](docs/configuration.md) · [Decision log](docs/decisions.md)
- [Costs](docs/costs.md) · [Security](docs/security.md) · [Secrets and rotation](docs/secrets.md)
- [CI/CD](docs/ci-cd.md) · [Chaos engineering](docs/chaos.md) · [Production readiness](docs/production-readiness.md)
- Runbooks: [upgrade](docs/runbooks/upgrade.md), [troubleshooting](docs/runbooks/troubleshooting.md),
  [rollback and recovery](docs/runbooks/disaster-recovery.md)
- [What changed compared to the old structure](docs/migration.md)
