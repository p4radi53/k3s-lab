# Internal ingress on our own domain

Status: done 2026-12-23 (decision: decisions/ingress-tls.md, "Public/internal ingress split") · Added: 2026-12-23

## Problem

Internal UIs are exposed with the Tailscale operator's `tailscale` IngressClass (Grafana since 2026-12-23):

- Every exposed app gets **its own proxy pod** (~50–100 MB). That adds up on 4 GB nodes, and the pods have no
  resource limits or placement (no `ProxyClass`); Grafana's proxy landed on main.
- The names are `<app>.tailacd935.ts.net`, not our domain. A Tailscale Ingress only serves `*.ts.net` with its own
  certificates, so `grafana.lab.p4radi53.com` is not possible this way.

## Proposed solution

Run a second ingress controller for the tailnet only, next to the public Traefik:

```
public:   demo.lab.p4radi53.com   → 167.233.193.253 → traefik           (internet, HTTP-01)
private:  *.int.lab.p4radi53.com  → 100.x.y.z       → traefik-internal  (tailnet only, DNS-01 wildcard)
```

1. **traefik-internal**: a second Traefik with IngressClass `traefik-internal`, behind a single `Service` with
   `loadBalancerClass: tailscale`, so the operator gives it one tailnet IP (tag:k8s).
2. **DNS**: one Cloudflare record `*.int.lab.p4radi53.com → <tailnet IP>`. It is public but only works inside the
   tailnet. No split DNS, because that would need our own nameserver in the tailnet.
3. **TLS**: a cert-manager `ClusterIssuer` for DNS-01 with Cloudflare, plus one wildcard `Certificate`. A wildcard
   keeps the individual app names out of the CT logs.
4. **Apps**: switch Grafana (and later Prometheus, Argo CD) to `ingressClassName: traefik-internal`. Remove the
   Tailscale Ingress, which also removes its proxy pod and the `grafana` tailnet device.

## Costs / open points

- New secret: a Cloudflare API token (Zone:DNS:Edit for p4radi53.com only), through Ansible bootstrap for now,
  like the other Secrets.
- The DNS record points at a tailnet IP that changes on a rebuild, the same manual Cloudflare step as `demo.lab`.
  This could be automated with external-dns or Terraform later.
- Worth writing an ADR when this is done (public/internal ingress split).

## Follow-ups

- Automate the `*.int.lab` (and `*.lab`) Cloudflare records: external-dns (reads the Service's
  tailnet IP) or the Terraform Cloudflare provider. Today both are set by hand.
- Switch the wildcard `Certificate` from `letsencrypt-dns-staging` to `letsencrypt-dns-prod` once the
  staging one is Ready.
- Move Prometheus, Alertmanager and Argo CD UIs behind `traefik-internal`.
- Optional: ServiceMonitor for traefik-internal's metrics; move the remaining Tailscale proxies to
  ProxyClass `worker-small`.
