# CLAUDE.md

k3s-lab: a two-node k3s cluster on Hetzner Cloud (Terraform → Ansible → Argo CD GitOps), built as a
one-month hands-on DevOps learning lab. The GitHub repo `p4radi53/k3s-lab` is **public**.
Start with `docs/README.md` (diagram and map), then the decision log for the part you touch.

## Working with the user

- Explain key decisions briefly (why, what was rejected). Work in small steps and verify each one.
- Keep answers concise. The user sometimes does a step themselves: give the command, then wait.
- Record a new decision as a dated entry in `docs/decisions/<part>.md` (append-only; a changed
  decision is a new entry naming what it replaces). Planned work goes in `docs/backlog/`.

## Hard rules

- **Secrets:** never ask the user to paste a secret into chat. `HCLOUD_TOKEN` and `BWS_ACCESS_TOKEN`
  (Bitwarden machine account) live in `~/.env` (mode 400), with copies of the app secrets as a fallback. Load only the needed line, for one
  command: `HCLOUD_TOKEN="$(grep -E '^HCLOUD_TOKEN=' ~/.env | cut -d= -f2- | tr -d '"')" terraform plan`.
  If the user needs a secret value, copy it with `pbcopy`; never print it. App Secrets come from
  Bitwarden Secrets Manager through External Secrets (`kubernetes/external-secrets/manifests/`);
  `ansible/bootstrap.yml` makes only what ESO can't start without (see `docs/decisions/secrets.md`).
- **Never commit** tokens, Terraform state, `*.tfvars`, private keys or kubeconfig (see
  `.gitignore`). jj snapshots every non-ignored file: check `jj status` / `jj diff` for secrets
  before every describe and push.
- **Money and data:** before `terraform apply`/`destroy`, or anything that costs money or deletes
  data (PVCs, volumes, namespaces), show the `terraform plan` (or what goes) plus the expected
  monthly cost, and wait for an explicit yes. Budget: €12–18/month.
- **Terraform state lives only in `/Users/p4radi53/repos/k8s`.** Never run Terraform (other than
  `fmt`/`validate` with `-backend=false`) from another workspace.
- **Versions:** check current official docs (`ctx7` CLI) for versions and syntax; pin everything
  (charts, images, k3s, actions by SHA, downloads by version + SHA256).
- **VCS:** use `jj`, never `git`. Commit/push only when the user asks. Commit trailer:
  `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`
- **Never push to `main`; open a PR.** The `main` ruleset (`.github/rulesets/main.json`) rejects
  direct pushes and needs the 5 CI checks green; nobody bypasses it except the `app.yml` bot.
  Never merge a PR yourself (`gh pr merge`, auto-merge): the user merges. Changing the ruleset =
  edit the JSON in a PR, then the user runs `.github/rulesets/apply.sh`.
- **Privacy:** don't send the user's personal details (email etc.) to external services. The
  Let's Encrypt account has no email on purpose (`kubernetes/cluster-issuers/letsencrypt.yaml`).
- **Design limits:** no hetzner-k3s or ready-made modules; no paid load balancer (Traefik uses
  hostPort on main); ports 22 and 6443 are never public (Tailscale only). Never enable Tailscale
  Funnel; no sensitive words in tailnet device names.

## Layout

| Path | Purpose |
|---|---|
| `terraform/` | Hetzner network, firewalls (by label), servers, cloud-init (`cloud-init/main.sh.tftpl`) |
| `ansible/` | `harden.yml` → `preflight.yml` → `k3s.yml` → `bootstrap.yml` (Secrets, CCM, Argo CD + `root` app) |
| `kubernetes/argocd/` | One Argo CD Application per file; the `root` app syncs this folder |
| `kubernetes/<app>/` | Helm `values.yaml` or plain manifests referenced by those Applications |
| `app/` | Demo FastAPI app (image to `ghcr.io/p4radi53/k3s-lab-demo`) |
| `.github/workflows/` | `ci.yml` static checks; `app.yml` builds the demo image and bumps its tag |
| `.github/rulesets/` | `main` ruleset as JSON + `apply.sh` (run by the user after the PR merges) |
| `docs/` | `decisions/` (why), `runbooks/rebuild.md` (destroy and rebuild), `backlog/` |

## How changes reach the cluster

- PR merged into `main` → Argo CD `root` app syncs `kubernetes/argocd/*` → each app syncs (automated,
  prune, selfHeal). Helm apps use two sources: pinned chart + `$values` from this repo.
  Adding an app = adding one file in `kubernetes/argocd/`.
- Child apps poll every ~3 min; to sync now:
  `kubectl -n argocd annotate application <app> argocd.argoproj.io/refresh=normal --overwrite`
- Changes to `app/` on main: the `app` workflow's bot commits a new image tag to
  `kubernetes/demo/deployment.yaml`. So `main` moves under you: run
  `jj git fetch && jj rebase -d main` before starting and again before pushing.
- CI never touches the cluster; Terraform and Ansible are run by hand from the Mac.

## Cluster constraints

- Two CX23 nodes (2 vCPU, 4 GB): `k3s-lab-main` (10.0.1.10: k3s server, Traefik, Argo CD,
  cert-manager, CCM/CSI) and `k3s-lab-worker-1` (10.0.1.20). Keep requests/limits low.
- Heavy observability (Prometheus, Alertmanager, Grafana, operator, Loki) is pinned to
  `k3s-lab-worker-1`.
- k3s uses SQLite (no etcd) and runs scheduler/controller-manager/proxy in one process, so the
  kube-prometheus-stack monitors for those and etcd are off. Don't turn them back on.
- Let's Encrypt prod allows 5 duplicate certs/week: test new hosts with `letsencrypt-staging`.
- kubectl and SSH go over Tailscale (`k3s-lab-main` MagicDNS name). Grafana (tailnet only, via
  `traefik-internal`): https://grafana.int.lab.p4radi53.com. Demo: https://demo.lab.p4radi53.com.
- Two Traefiks: public `traefik` (kube-system) and `traefik-internal`. Internal UIs use
  `ingressClassName: traefik-internal`; never drop either one's `ingressClass` pin.

## Validate locally (same as CI, `.github/workflows/ci.yml`)

Locally only `terraform` and `helm` are installed; `kubeconform`, `ansible-lint`, `shellcheck`
and `gitleaks` are not (ask before installing). Versions are pinned in `ci.yml`.

```sh
# Terraform (from terraform/)
terraform fmt -check -recursive -diff
terraform init -backend=false -lockfile=readonly -input=false && terraform validate
# Ansible (from ansible/; production profile, includes syntax check)
ansible-galaxy collection install -r requirements.yml -p collections && ansible-lint
# Plain manifests (repo root)
CRD='https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json'
find kubernetes -name '*.yaml' ! -name 'values.yaml' -print0 \
  | xargs -0 kubeconform -strict -summary -schema-location default -schema-location "$CRD"
# A chart with our values (chart/version per app: see ci.yml or kubernetes/argocd/<app>.yaml)
helm template kps prometheus-community/kube-prometheus-stack --version 96.9.4 -n monitoring \
  -f kubernetes/monitoring/values.yaml \
  | kubeconform -strict -summary -skip CustomResourceDefinition -schema-location default -schema-location "$CRD" -
# Secrets in history
gitleaks git --no-banner --redact --exit-code 1 .
```

CI also runs shellcheck on the cloud-init template with dummy values (see the `shell` job).
It does not run actionlint. When you bump a chart version, bump it in both
`kubernetes/argocd/<app>.yaml` and `ci.yml`.

## Parallel agents

- One jj workspace per agent: `jj workspace add --name <name> -r main ../k8s-<name>`.
- Touch only the files of your task. Rebase on `main` before pushing
  (`jj git fetch && jj rebase -d main`).
- Deliver through a PR on your own bookmark (`<type>/<topic>`, e.g. `chore/branch-protection`).
  After `jj commit -m ...` the change is `@-`. First push: `jj git push --named <bm>=@-`, then
  `gh pr create --head <bm> --base main --title ... --body ...`. To update the PR: rebase,
  `jj bookmark set <bm> -r @-`, `jj git push --bookmark <bm>` (a force-push of your own branch is
  fine; only `main` is protected). PR bodies end with "🤖 Generated with [Claude Code](https://claude.com/claude-code)".
- Never run Terraform from a workspace (state is in `/Users/p4radi53/repos/k8s` only).
