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

### 2026-12-23 · Own alert rules on top of the chart defaults; Loki ruler sends to Alertmanager
- **Decision:** `additionalPrometheusRulesMap.lab-alerts` in the kps values: Argo CD app OutOfSync or
  Degraded/Missing for 15m, cert-manager certificate expiring (< 21d warning, < 7d critical) or not
  Ready for 30m, node Memory/Disk/PID pressure as warning, and containers OOMKilled. Argo CD is
  scraped by a PodMonitor on the application controller; cert-manager by its chart's ServiceMonitor.
  Loki's ruler (inside the single binary) evaluates LogQL rules from the `loki-alert-rules` ConfigMap
  (Loki values, `extraObjects`) and sends to `kps-kube-prometheus-stack-alertmanager:9093`, so log
  alerts share the Slack route.
- **Why:** the defaults already cover disk filling, memory > 90% and load, but have no Argo CD or
  cert-manager alerts. They send node pressure only as `info` (null receiver) and have no OOM-kill alert.
- **Rejected:** a separate Argo CD metrics Service (Argo CD comes from `bootstrap.yml`; changing it
  means re-running Ansible); the Loki chart's `ruler.directories` (renders its ConfigMaps only in
  Distributed mode, so the single-binary pod would mount a missing ConfigMap); the rules sidecar
  (an extra container plus RBAC to read ConfigMaps and Secrets); an OOMKilled log alert (the kernel
  kills the process; Alloy only ships pod logs, so no such line reaches Loki).
- **Gotcha:** the Loki chart passes `extraObjects` through `tpl`, so rule annotations there can't
  use `{{ $labels }}`.
- **Gotcha:** Loki logs every query at `level=info`, including the ruler's own. The error-rate rule
  drops `level=info|debug` lines; otherwise it would match its own query text.
