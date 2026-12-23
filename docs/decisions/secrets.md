# Secrets: Bitwarden Secrets Manager + External Secrets Operator

App secrets live in Bitwarden Secrets Manager (EU cloud, free plan, project `k3s-lab`). The External
Secrets Operator (ESO) copies them into Kubernetes Secrets; Git holds only `ExternalSecret` objects,
which name a Bitwarden secret but carry no value. Code: `kubernetes/external-secrets/`,
`kubernetes/bitwarden-sdk-server/`, `kubernetes/argocd/{external-secrets,bitwarden-sdk-server,external-secrets-config}.yaml`.
Migration plan: `docs/backlog/secrets-to-bitwarden.md`.

## Decisions

### 2026-12-23 · Bitwarden Secrets Manager through External Secrets Operator
- **Decision:** ESO (chart 3.0.0) with one `ClusterSecretStore` "bitwarden" for Bitwarden Secrets
  Manager on the EU cloud (`api.bitwarden.eu`, `identity.bitwarden.eu`). A read-only machine account
  (`k3s-lab-eso`) on project `k3s-lab`; its token is the one Bitwarden credential kept outside
  Bitwarden (`~/.env` → `bootstrap.yml` → `external-secrets/bitwarden-access-token`). Replaces, for
  app secrets, "Secrets come from ~/.env through Ansible" (`bootstrap.md`) and the parts of the
  Cloudflare token (`ingress-tls.md`) and OAuth client (`tailscale-operator.md`) entries that say
  bootstrap creates them.
- **Why:** the same pull-from-a-vault pattern companies use; nothing encrypted or secret in the public
  repo; rotation = change the value in Bitwarden (ESO refreshes hourly); a rebuild needs one token.
  Free plan: 2 users, 3 projects, 3 machine accounts, unlimited secrets.
- **Rejected:** Sealed Secrets (key is tied to the cluster; encrypted blobs in a public repo); SOPS +
  age (needs an Argo CD plugin; blobs in a public repo); self-hosted Vault (RAM and unseal/backup work
  on 4 GB nodes); Bitwarden's own sm-kubernetes operator (needs a token Secret in every namespace);
  Vaultwarden (doesn't implement Secrets Manager); Infisical (simpler wiring, no SDK server, but the
  user already uses Bitwarden).
- **Gotcha:** an outage at Bitwarden only stops refreshes: the Secrets keep their last value. A
  rebuild during an outage can't fetch them; `~/.env` is the fallback.

### 2026-12-23 · Bitwarden SDK server as its own app, v0.8.1, with a cert-manager certificate
- **Decision:** ESO talks to Bitwarden through `bitwarden-sdk-server` (a REST wrapper around the
  Rust SDK). It runs from its own OCI chart (v0.8.1), not the copy inside the ESO chart (pinned to
  v0.6.0). Its HTTPS certificate is a self-signed cert-manager `Certificate` with the service DNS name
  as a SAN; the store trusts it through `caProvider` (the Secret's `ca.crt`), so no CA is pasted in Git.
- **Why:** v0.8.0 added a persisted login session; without it every request logs in again and
  Bitwarden answers 429. The SDK server only serves HTTPS, and Go rejects certificates without SANs
  (the common "legacy Common Name field" failure).
- **Gotcha:** the chart hard-codes the service name `bitwarden-sdk-server`; the certificate's DNS
  names must match `bitwarden-sdk-server.external-secrets.svc.cluster.local`.

### 2026-12-23 · Lean ESO: controller only
- **Decision:** `webhook.create: false`, `certController.create: false`; controller and SDK server
  pinned to `k3s-lab-worker-1` with low limits.
- **Why:** two fewer pods on 4 GB nodes. The webhook only validates objects (the CRD schemas still
  do), conversion is off (v1 only), and the cert-controller exists only for the webhook's certificate.
- **Rejected:** webhook certificates from cert-manager (as for the Prometheus operator): still a pod
  we don't need.

### 2026-12-23 · Remote keys by name, `creationPolicy: Orphan`, alerts on failed syncs
- **Decision:** `ExternalSecret`s refer to Bitwarden secrets by name, not UUID, and use
  `creationPolicy: Orphan`. All of them live in `kubernetes/external-secrets/manifests/`.
  `ExternalSecretNotSynced` and `ClusterSecretStoreNotReady` (30m, warning) go to Slack.
- **Why:** names are readable; the provider errors if two secrets in the project share a name, so a
  duplicate can't be picked silently. `Orphan` keeps the Secret if the `ExternalSecret` or its app is
  deleted (with `Owner` it would be garbage-collected and Alertmanager, the CCM etc. would break),
  and it overwrites a Secret made earlier by hand or by Ansible. One folder = one list of which
  Secrets come from Bitwarden.
- **Rejected:** `dataFrom.find` (ignores filters for this provider, keys by UUID).

### 2026-12-23 · All four app secrets in one PR
- **Decision:** Slack webhook, Cloudflare token, Tailscale OAuth client and `hcloud` move together.
- **Why:** there is no dev cluster, so splitting buys no test environment. Nothing deletes a live
  Secret: ESO overwrites them with the same values, and if it fails they keep their current value.
  Value fingerprints (sha256) are compared before and after the merge.
- **Rejected:** one PR per secret (more merges, same live-cluster risk).
