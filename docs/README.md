# k3s-lab docs

A small k3s cluster on Hetzner Cloud, built to learn DevOps hands-on. Everything is rebuilt from
this repo plus a few secrets in `~/.env`.

```
                         internet
                            │ 80/443 only (Hetzner firewall)
                            ▼
 ┌──────────── Hetzner fsn1, private network 10.0.1.0/24 ────────────┐
 │  k3s-lab-main (CX23)                  k3s-lab-worker-1 (CX23)     │
 │  k3s server · Traefik (hostPort)      monitoring · Loki · operator│
 │  Argo CD · cert-manager · CCM/CSI     demo app · traefik-internal │
 │                                       external-secrets            │
 └───────────────▲───────────────────────────────▲──────────────────┘
                 │ Tailscale (admin: SSH, kubectl)│ Tailscale (*.int.lab → traefik-internal)
                 └────────────── your Mac ────────┘
```

| Layer | Tool | Where |
|---|---|---|
| Infrastructure (servers, network, firewalls) | Terraform | `terraform/` |
| Hosts (hardening, k3s) and cluster bootstrap | Ansible | `ansible/` |
| Everything inside the cluster | Argo CD (app of apps) | `kubernetes/` |
| App secrets (pulled into Secrets) | Bitwarden Secrets Manager + External Secrets | `kubernetes/external-secrets/` |
| Checks | GitHub Actions (static only) | `.github/workflows/` |
| Protection of `main` (PR + green CI) | GitHub repository ruleset | `.github/rulesets/` |

## What's where

- `decisions/`: one file per setup part with dated decision entries (decision · why · rejected ·
  gotchas). The top of each file says what the part is; the entries below are append-only, so a
  changed decision is a new entry that names what it replaces.
  - [platform.md](decisions/platform.md): Hetzner, network, Tailscale admin access, k3s, GitOps split, CI, jj,
    `main` ruleset (PRs only)
  - [bootstrap.md](decisions/bootstrap.md): Ansible bootstrap, Secrets, CCM, CSI, Argo CD
  - [ingress-tls.md](decisions/ingress-tls.md): Traefik (public and internal), cert-manager, Let's
    Encrypt (HTTP-01, DNS-01), DNS, demo app
  - [observability.md](decisions/observability.md): kube-prometheus-stack, Grafana, Loki, Alloy
  - [tailscale-operator.md](decisions/tailscale-operator.md): the operator, tags, ProxyClass
  - [secrets.md](decisions/secrets.md): Bitwarden Secrets Manager, External Secrets Operator, SDK server
- `runbooks/`: commands in order. [rebuild.md](runbooks/rebuild.md) (destroy and rebuild from Git).
- `backlog/`: one file per planned change (problem, proposed solution, costs).
  - [internal-ingress.md](backlog/internal-ingress.md) (done; follow-ups listed there)
  - [secrets-to-bitwarden.md](backlog/secrets-to-bitwarden.md) (in progress)

How the components work is left to their official docs and the comments in the manifests; these
docs keep only what exists nowhere else: why, what was rejected, and what bit us.
