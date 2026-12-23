# Tailscale operator: internal UIs on the tailnet

The Tailscale Kubernetes Operator puts cluster services on the tailnet. Today Grafana is exposed
with a Tailscale Ingress at https://grafana.tailacd935.ts.net, reachable only from tailnet devices.
Code: `kubernetes/argocd/tailscale-operator.yaml`, `kubernetes/tailscale-operator/values.yaml`,
`grafana.ingress` in `kubernetes/monitoring/values.yaml`, the `operator-oauth` task in
`ansible/bootstrap.yml`.

```
Mac (tailnet) → grafana.tailacd935.ts.net (100.x) → ts-kps-grafana pod → kps-grafana:80
```

## Decisions

### 2026-12-23 · Expose internal UIs with a per-app Tailscale Ingress
- **Decision:** operator chart 1.106.6 (same version as on the nodes) in namespace `tailscale`,
  pinned to the worker. Each internal UI gets an Ingress with `ingressClassName: tailscale`.
- **Why:** nothing public, real HTTPS, declarative through Argo CD, no manual steps per visit.
- **Rejected:**
  - `kubectl port-forward`: manual and stops with the terminal (kept for one-off debugging).
  - Subnet router for `10.43.0.0/16`: ClusterIPs change when Services are recreated.
  - NodePort on the Tailscale IP: random port, no TLS.
  - Public Ingress with SSO (oauth2-proxy): more parts, and the UI would be on the internet.
- **Gotcha:** the first HTTPS request fails or hangs about 40 s while the proxy gets its certificate
  (DNS-01 on `ts.net`). The log shows `tls-cert-pending` until `got cert`.
- **Gotcha:** a Tailscale Ingress only serves its `*.ts.net` name; our own domain isn't possible
  this way (backlog/internal-ingress.md).
- **Revisit when:** the 2nd–3rd internal UI is exposed: one proxy pod per app gets costly on 4 GB
  nodes (backlog/internal-ingress.md).

### 2026-12-23 · Tags and OAuth client
- **Decision:** policy file `tagOwners`: `tag:k8s-operator` (owner list empty) owns `tag:k8s`. OAuth
  client `k3s-lab-operator` with write scopes General/Services, Devices/Core and Keys/Auth Keys,
  tagged `tag:k8s-operator`. The operator device is named `k3s-lab-operator`; proxies get `tag:k8s`.
- **Why:** the operator can only create devices with tags it owns; the scopes are the minimum the
  operator needs.
- **Rejected for later:** workload identity federation (no static secret, but needs a public OIDC
  issuer for the cluster).

### 2026-12-23 · OAuth credentials through Ansible bootstrap
- **Decision:** `TS_OAUTH_CLIENT_ID` and `TS_OAUTH_CLIENT_SECRET` live in `~/.env`; bootstrap creates
  `tailscale/operator-oauth`. The chart gets no OAuth values.
- **Why:** same pattern as the other Secrets (see bootstrap.md).
- **Revisit when:** Secrets move to ESO or SOPS.

### 2026-12-23 · Grafana's Ingress inside the monitoring values
- **Decision:** Grafana's own `grafana.ingress` setting instead of a separate manifest.
- **Why:** it stays with Grafana and gets the backend name and port from the chart. No sync ordering
  is needed: an Ingress syncs fine before the `tailscale` IngressClass exists and waits for the
  operator.

### 2026-12-23 · HTTPS and MagicDNS on; public CT-log entry accepted; Funnel off
- **Decision:** MagicDNS and HTTPS certificates are enabled for the tailnet. The names get public
  Let's Encrypt certificates, so they appear in Certificate Transparency logs forever.
- **Why:** only the name is public. It resolves only through MagicDNS, to a 100.x address that isn't
  routed on the internet, and the tailnet policy controls access.
- **Rule:** no sensitive words in device names. Never set `tailscale.com/funnel: "true"`, because
  Funnel publishes a service on the internet.

### 2026-12-23 · No ProxyClass yet
- **Decision:** proxy pods (`ts-*`) run without resource limits or placement; Grafana's landed on main.
- **Why:** kept the first change small.
- **Revisit when:** main's memory gets tight, or with backlog/internal-ingress.md.

### 2026-12-23 · Internal UIs move behind traefik-internal; ProxyClass for proxies
Replaces "Expose internal UIs with a per-app Tailscale Ingress" and "No ProxyClass yet" above.

- **Decision:** internal UIs use `ingressClassName: traefik-internal` (ingress-tls.md, same date).
  The operator now exposes one `LoadBalancer` Service (device `k3s-lab-ingress-int`) instead of one
  Ingress per app. Grafana's Tailscale Ingress, its `ts-kps-grafana` proxy and the `grafana` device go
  away; Grafana is at https://grafana.int.lab.p4radi53.com. ProxyClass `worker-small` puts proxy pods on
  the worker with requests/limits.
- **Why:** one proxy pod regardless of the number of UIs; our own domain.
- **Kept:** the `tailscale` IngressClass and operator stay for anything that needs its own device.
