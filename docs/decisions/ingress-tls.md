# Ingress and TLS: Traefik, cert-manager, Let's Encrypt, demo app

Public traffic enters through the k3s-bundled Traefik on main (hostPort 80/443). cert-manager gets
Let's Encrypt certificates with HTTP-01. The demo app runs at https://demo.lab.p4radi53.com. Code:
`kubernetes/traefik/`, `kubernetes/cert-manager/`, `kubernetes/cluster-issuers/`, `kubernetes/demo/`,
`app/`, `.github/workflows/app.yml`.

## Decisions

### 2026-12-23 · Traefik on hostPort 80/443 on main, no load balancer
- **Decision:** keep k3s's bundled Traefik, configured with a `HelmChartConfig`: pinned to main,
  hostPort 80/443, Service type ClusterIP, rolling update with `maxSurge: 0`.
- **Why:** a Hetzner load balancer costs money; main's public IP plus hostPort does the job.
- **Rejected:** a Hetzner LB through the CCM; ingress-nginx.
- **Gotcha:** only one pod can hold a hostPort, so updates must replace the pod, never surge.
- **Gotcha:** chart v39+ nests redirections under `ports.web.http`; v40+ uses
  `service.spec.type` (`service.type` is silently ignored).
- **Consequence:** ingress is a single point of failure on main. Fine for a lab.

### 2026-12-23 · cert-manager with Let's Encrypt HTTP-01
- **Decision:** cert-manager v1.22.0 with two ClusterIssuers (`letsencrypt-staging`,
  `letsencrypt-prod`), HTTP-01 solved through Traefik. No ACME email.
- **Why:** HTTP-01 needs no DNS API token; Traefik is publicly reachable on port 80 anyway.
- **Rejected:** DNS-01 with Cloudflare (needs a token Secret). Reconsider for internal names
  (backlog/internal-ingress.md), where HTTP-01 can't work.

### 2026-12-23 · Redirect HTTP to HTTPS, except ACME challenges
- **Decision:** a permanent redirect on the `web` entrypoint, with `allowACMEByPass: true` so
  `/.well-known/acme-challenge/` stays on HTTP.
- **Gotcha:** without the bypass, the redirect breaks HTTP-01 and certificates never renew.

### 2026-12-23 · Staging first, prod sparingly
- **Decision:** test new hosts with `letsencrypt-staging`; the demo uses prod.
- **Why:** prod allows 5 duplicate certificates per week; 2 were used on 2026-12-23.
- **Gotcha:** each rebuild issues a new prod certificate (runbooks/rebuild.md #8).

### 2026-12-23 · DNS in Cloudflare, set by hand
- **Decision:** `*.lab.p4radi53.com` points at main's public IP, edited by hand in Cloudflare.
- **Consequence:** main's IP changes on a rebuild (runbooks/rebuild.md #1).
- **Revisit when:** the rebuild runs, via a Hetzner Primary IP or external-dns.

### 2026-12-23 · Demo app: image to ghcr.io, deployed through a Git commit
- **Decision:** a FastAPI app in `app/`. The `app` workflow builds the image to ghcr.io with tag
  `sha-<7 chars>`, then commits the new tag into `kubernetes/demo/`; Argo CD deploys it.
- **Why:** pull-based GitOps; CI never needs cluster credentials. A public image needs no pull secret.
- **Rejected:** `latest` tags; CI running `kubectl set image`.
