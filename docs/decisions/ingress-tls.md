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

### 2026-12-23 · Public/internal ingress split: second Traefik for the tailnet
Replaces the per-app Tailscale Ingress for internal UIs (tailscale-operator.md, same date) and
closes backlog/internal-ingress.md.

```
public:   demo.lab.p4radi53.com   → 167.233.193.253 (main) → traefik (kube-system)   HTTP-01
internal: *.int.lab.p4radi53.com  → 100.x (tailnet)        → traefik-internal        DNS-01 wildcard
```

- **Decision:** a second Traefik (chart 43.3.1, Traefik v3.8.2) in namespace `traefik-internal`,
  pinned to the worker, IngressClass `traefik-internal` (not default). Its only Service is a
  `LoadBalancer` with `loadBalancerClass: tailscale`: one tailnet device `k3s-lab-ingress-int`,
  proxy pod placed and limited by ProxyClass `worker-small`. One wildcard `Certificate` for
  `*.int.lab.p4radi53.com` from new ClusterIssuers `letsencrypt-dns-{staging,prod}` (DNS-01,
  Cloudflare), used as the default certificate through a `default` TLSStore. Cloudflare record
  `*.int.lab.p4radi53.com` (DNS only, not proxied) points at the tailnet IP, set by hand.
- **Why:** one proxy pod for any number of internal UIs instead of one per app; names on our own
  domain; one certificate whose CT-log entry shows only the wildcard. The record is public, but the
  100.x address only answers inside the tailnet.
- **Rejected:** more Tailscale Ingresses (a proxy pod and a `*.ts.net` name each); split DNS in the
  tailnet (needs our own nameserver); Tailscale ProxyGroup (HA, but more pods); per-namespace
  certificates (several issuances of the same names); one Traefik with two entrypoints (the public
  hostPort Traefik would also listen for internal hosts).
- **Gotcha:** both Traefiks report the same controller (`traefik.io/ingress-controller`, hard-coded).
  Without `providers.kubernetesIngress.ingressClass`, a Traefik serves *every* IngressClass with that
  controller, so the public one would publish Grafana on main's public IP. Both are now pinned to
  their class name (`kubernetes/traefik/helmchartconfig.yaml`, `kubernetes/traefik-internal/values.yaml`).
- **Gotcha:** Traefik doesn't filter TLSStores by class; a `default` TLSStore in any namespace would
  replace the public Traefik's default certificate. Each Traefik sets
  `providers.kubernetesCRD.defaultTLSResourcesNamespace` to its own namespace.
- **Gotcha:** the traefik.io CRDs belong to k3s's `traefik-crd` HelmChart; the Argo CD app sets
  `skipCrds: true` so the two never fight over them.
- **Gotcha:** until `*.int.lab` exists, `*.lab` also matches `grafana.int.lab` and resolves to main's
  public IP, where the public Traefik answers 404. Once `*.int.lab` exists, `*.lab` no longer covers
  names below `int.lab`.
- **Consequence:** the tailnet IP changes when the proxy is recreated (rebuild, device removed), and
  the Cloudflare record must follow by hand (runbooks/rebuild.md #10).
- **Revisit when:** a third manual DNS step appears: external-dns or the Terraform Cloudflare
  provider for both records.

### 2026-12-23 · DNS-01 with a Cloudflare API token
Replaces "HTTP-01 only" from the cert-manager entry above for internal and wildcard names.

- **Decision:** ClusterIssuers `letsencrypt-dns-staging` / `letsencrypt-dns-prod`, solver limited to
  the zone `p4radi53.com`. Token with Zone:DNS:Edit and Zone:Zone:Read for that zone only, in
  `~/.env` as `CLOUDFLARE_API_TOKEN`; `ansible/bootstrap.yml` creates `cert-manager/cloudflare-api-token`
  (tag `cloudflare` to run only that part). The wildcard starts on staging.
- **Why:** tailnet-only names can't be validated over HTTP; wildcards need DNS-01 anyway. Zone:Read
  is needed for cert-manager to look up the zone ID (cert-manager Cloudflare docs).
- **Rejected:** a global API key (full account access); committing the token, even encrypted, before
  Secrets have a proper tool (ESO/SOPS).
