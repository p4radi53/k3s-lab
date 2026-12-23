# Observability: metrics, dashboards, logs

kube-prometheus-stack (Prometheus, Alertmanager, Grafana, node-exporter, kube-state-metrics) for
metrics, Loki for logs, Alloy to ship them. Grafana is reachable on the tailnet
(see tailscale-operator.md). Code: `kubernetes/monitoring/`, `kubernetes/loki/`, `kubernetes/alloy/`.

## Decisions

### 2026-12-23 · kube-prometheus-stack, heavy parts on the worker
- **Decision:** chart 96.9.4, with Prometheus, Alertmanager, Grafana and the Prometheus operator pinned to `k3s-lab-worker-1`
  and explicit memory limits.
- **Why:** main already carries the k3s server, Traefik and Argo CD; 4 GB per node.
- **Gotcha:** k3s runs scheduler, controller-manager and kube-proxy in one process and uses SQLite,
  not etcd. Those scrape targets don't exist, so their monitors and alerts are turned off (otherwise
  they only fire "down").
- **Gotcha:** ServiceMonitors and rules are picked up from every app, not only those labelled for this
  Helm release.

### 2026-12-23 · Grafana: no persistence, admin password from bootstrap
- **Decision:** dashboards and datasources come from Git (sidecar ConfigMaps); no PVC. The admin
  password is the `monitoring/grafana-admin` Secret created once by `bootstrap.yml`.
- **Why:** Grafana stays disposable and rebuildable. A chart-generated password would change on
  every Argo CD render.
- **Gotcha:** the memory limit had to go to 512Mi; Grafana uses about 250 MiB right after start, so
  256Mi was too tight.

### 2026-12-23 · Loki in monolithic mode, 7-day retention
- **Decision:** Loki 3.7.11, single binary, chunks and index on a local volume, retention enforced by
  the compactor.
- **Why:** far below 100 GB/day; one pod is the cheapest option.
- **Rejected:** simple-scalable and distributed modes (they need object storage and more pods).
- **Revisit when:** logs outgrow one volume, or Hetzner Object Storage gets added.

### 2026-12-23 · Alloy as a DaemonSet, reading logs through the Kubernetes API
- **Decision:** one Alloy per node using `loki.source.kubernetes`, with an RBAC role trimmed to pod
  discovery and log tailing.
- **Why:** no privileged container, no root, no hostPath on `/var/log`. The extra kubelet load is
  irrelevant at this size.
- **Rejected:** Promtail (deprecated in favour of Alloy); reading log files from hostPath.
- **Gotcha:** the chart's default role can read every Secret and ConfigMap in the cluster; trimmed
  for least privilege.

### 2026-12-23 · Grafana queries Loki directly
- **Decision:** the Loki datasource points at `loki.monitoring.svc.cluster.local:3100`, no gateway.
- **Why:** one less pod; there is no multi-tenancy or auth to enforce.

### 2026-12-23 · Operator webhook certs from cert-manager, not Helm-hook Jobs
- **Decision:** `prometheusOperator.admissionWebhooks.certManager.enabled: true`.
- **Why:** under Argo CD the chart's admission create/patch hook Jobs (and their RBAC) were
  re-created on every sync, so the controller refreshed `monitoring` every ~2s at ~1.2 CPU.
