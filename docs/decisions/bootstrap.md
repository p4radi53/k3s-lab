# Bootstrap: Secrets, CCM, CSI, Argo CD

`ansible/bootstrap.yml` installs what the cluster can't run without, then hands over to Argo CD,
which syncs `kubernetes/argocd/` (app of apps). Code: `ansible/bootstrap.yml`, `kubernetes/argocd/`,
`kubernetes/hcloud-csi/`.

## Decisions

### 2026-12-23 · Ansible bootstraps only what the cluster needs to start
- **Decision:** bootstrap creates the Secrets, installs the Hetzner CCM (through k3s's
  helm-controller) and Argo CD with one `root` Application. Everything else lives in `kubernetes/`.
- **Why:** until the CCM runs, no ordinary pod (Argo CD included) can schedule, so the CCM can't
  come from Argo CD. Keeping bootstrap minimal keeps Git the source of truth.
- **Rejected:** installing apps with Ansible or Helm by hand.

### 2026-12-23 · Secrets come from ~/.env through Ansible, not from Git
- **Decision:** `hcloud`, `monitoring/grafana-admin` and `tailscale/operator-oauth` are created by
  `bootstrap.yml`. Values come from `~/.env` (mode 400), are loaded only for that one command, and
  are piped to `kubectl apply -f -` on stdin (not in argv, not on disk, `no_log`).
- **Why:** plain Secrets can't go in Git, and Argo CD only deploys Git.
- **Rejected for now:** Sealed Secrets (the key dies with the cluster on a rebuild), SOPS + age, and
  External Secrets Operator with an external vault (Hetzner has none; Infisical or Bitwarden
  would work). Kept simple until there are more secrets.
- **Gotcha:** the Grafana password is random and created once; rerunning bootstrap never rotates it.
  `hcloud` and `operator-oauth` are re-applied on every run, so a rotated token is picked up.
- **Gotcha:** Secrets use `data:` (base64), not `stringData:`: `stringData` is never stored, so apply
  would always report "configured".
- **Revisit when:** more secrets appear, or before the rebuild. Move all of them to ESO or SOPS so
  only one starting secret stays in bootstrap.

### 2026-12-23 · One Hetzner token for Terraform and the cluster
- **Decision:** the CCM and CSI use the same `HCLOUD_TOKEN` as Terraform.
- **Why:** one token to manage in a lab.
- **Rejected:** a separate, scoped CCM token (better blast radius, more to manage).

### 2026-12-23 · Hetzner CCM with routes and load balancers off
- **Decision:** the CCM sets node IPs and labels and removes the "uninitialized" taint; routes and
  load balancers are disabled.
- **Why:** flannel VXLAN already does pod networking, and there is no paid load balancer (Traefik
  uses hostPort).

### 2026-12-23 · Hetzner CSI for volumes
- **Decision:** the `hcloud-csi` chart through Argo CD, reusing the `hcloud` Secret.
- **Gotcha:** `reclaimPolicy: Delete` only works while the cluster is alive. Volumes survive a
  `terraform destroy` and keep costing money (runbooks/rebuild.md #7).

### 2026-12-23 · Argo CD trimmed, app of apps, multi-source Helm apps
- **Decision:** Argo CD without Dex, notifications and ApplicationSet. The `root` Application syncs
  `kubernetes/argocd/`. Helm apps use two sources: the pinned chart, and `$values` from this repo.
  Automated sync with prune and selfHeal.
- **Why:** less memory on 4 GB nodes; adding an app means adding one file to `kubernetes/argocd/`.
- **Gotcha:** refreshing `root` doesn't make existing child apps fetch the new commit; they poll
  every ~3 minutes. To see a change now, refresh that app:
  `kubectl -n argocd annotate application <app> argocd.argoproj.io/refresh=normal --overwrite`.

### 2026-12-23 · App secrets move to Bitwarden; bootstrap keeps what ESO can't start without
- **Decision:** replaces "Secrets come from ~/.env through Ansible" for app secrets (see
  `secrets.md`). Bootstrap still creates `hcloud` (the CCM needs it before any pod, ESO included, can
  schedule), `grafana-admin` (random, never leaves the cluster) and the new
  `external-secrets/bitwarden-access-token` (`--tags bitwarden`). Cloudflare and Tailscale leave
  bootstrap (their env vars and the `cloudflare` tag are gone). `hcloud` is now created only when
  missing, and ESO keeps it in sync from Bitwarden, so a rerun with an old `~/.env` can't undo a
  rotation. The tailscale and cert-manager namespaces stay in bootstrap as targets for ESO.
- **Why:** one starting secret for everything ESO can manage; bootstrap stays only for the
  chicken-and-egg cases.
