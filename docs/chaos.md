# Chaos engineering

Experiments are off by default and possible only in sandbox. The code enforces this:

- Terraform rejects `chaos_mesh` and `fis` in the production profile, and the `gitops/apps` chart rejects `chaos_mesh` as well;
- Chaos Mesh sees only namespaces with the annotation `chaos-mesh.org/inject=enabled`, and only `chaos-sandbox` has it;
- the FIS role can stop only Karpenter nodes of this cluster;
- the experiments are not part of Argo CD and start only with a command.

## Running

```hcl
# live/sandbox/env.hcl
features = {
  chaos_mesh       = true
  fis              = true
  sample_workloads = true
}
```

```bash
make deploy
make chaos-test                                    # all Chaos Mesh experiments
make chaos-test EXPERIMENTS="pod-kill cpu-stress"
make chaos-test EXPERIMENTS=spot-interruption      # AWS FIS, stops a real node
```

The script checks the steady state, injects a fault, verifies that it was really injected, measures the share of successful
requests and waits for recovery.

| Experiment | Fault | Availability target |
|---|---|---|
| `pod-kill` | One pod is deleted | 95% |
| `network-latency` | 200 ms delay | 99% |
| `network-loss` | 20% packet loss | 80% |
| `cpu-stress` | 90% CPU load in one pod | 95% |
| `memory-stress` | Memory limit exceeded, OOMKilled | 95% |
| `spot-interruption` | Spot interruption through FIS | 95% |
| `node-termination` | Immediate loss of a node | 90% |

The targets are preliminary. Adjust them after the first runs.

**Possible problem.** Network experiments need the kernel module `sch_netem`. Whether the AL2023 AMI for EKS includes it has not been
verified. If an experiment does not reach `AllInjected`, run `modprobe sch_netem` on the node.

## Robusta and HolmesGPT

Enable `external_secrets`, `monitoring`, `robusta` and `holmesgpt`, and set the [secret](secrets.md). Then run `memory-stress`: the
container is killed for exceeding its memory limit, Robusta sends an incident to Slack and HolmesGPT adds an investigation. The
script checks only the availability of the service, so check in Slack yourself that the notification has arrived.
