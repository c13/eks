# Secrets and rotation

Secrets are stored in AWS Secrets Manager. External Secrets Operator turns them into Kubernetes Secrets and refreshes them every
hour. Git, plans and state do not contain the values.

## Compromised Grafana password

Old commits of this public repository (starting with `ad071c6`, file `cluster/helm/prometheus-stack/values.yaml`) contain the
Grafana administrator password. **Assume that everybody knows it.**

1. Change it everywhere it was used, including other systems.
2. Check the login history of those systems.
3. Removing it from the Git history is optional: that does not delete the copies other people have. The new code does not use
   this password.

## What to set manually

These values come from external systems, so Terraform creates only an empty secret.

| Secret | Keys | Needed when |
|---|---|---|
| `<cluster>/alertmanager` | `slack-url`, `watchdog-url` | `monitoring` in production |
| `<cluster>/robusta` | `SLACK_API_KEY`, `ROBUSTA_SIGNING_KEY`, `OPENAI_API_KEY` | `robusta` |

```bash
# Values are typed in an editor and do not end up in the shell history.
f=$(mktemp) && ${EDITOR:-vi} "$f"     # {"slack-url": "...", "watchdog-url": "..."}
aws secretsmanager put-secret-value --secret-id eks-lab-prod/alertmanager --secret-string "file://$f"
rm "$f"
```

`watchdog-url` is the address of an external monitoring service (healthchecks.io, Dead Man's Snitch and similar). Prometheus sends
it a constant signal; when the signal stops, the service reports that monitoring is down.

## Rotation

| Secret | How |
|---|---|
| Grafana | Increase `secret_string_wo_version` in `modules/platform/secrets.tf`, run `make deploy`, then apply the password with the command below |
| Alertmanager, Robusta | Revoke the old value at the provider, write the new one with `put-secret-value` |
| Argo CD admin | `argocd account update-password`, then delete `argocd-initial-admin-secret` |

Grafana reads the password from the Secret only on the first start with an empty database. The database is not stored on a volume
here, so a restart is enough: `kubectl -n monitoring rollout restart deploy/kube-prometheus-stack-grafana`.

To avoid waiting an hour: `kubectl -n monitoring annotate externalsecret grafana-admin force-sync=$(date +%s) --overwrite`.
