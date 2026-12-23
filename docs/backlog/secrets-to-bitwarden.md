# Secrets to Bitwarden (External Secrets Operator)

Status: in progress · Added: 2026-12-23 · Decision: decisions/secrets.md

## One PR

There is no dev cluster, so every step would be tested on the live cluster anyway; the migration is
one PR. It deletes no live Secret: ESO overwrites the existing ones with the same values (and with
`Orphan` never deletes them), so if ESO fails they keep working. Bootstrap changes only affect the
next run.

1. **Before merging:** `ansible-playbook bootstrap.yml --tags bitwarden` with `BWS_ACCESS_TOKEN`
   (creates `external-secrets/bitwarden-access-token`).
2. **After merging:** the store is Ready; `alertmanager-slack`, `cloudflare-api-token`,
   `operator-oauth` and `hcloud` are SecretSynced; their value fingerprints (sha256) match the ones
   taken before the merge; Alertmanager still posts to Slack, the CCM/CSI and Tailscale operator
   still work.
3. Later, optional: Terraform reads `HCLOUD_TOKEN` from Bitwarden (`bws run`) instead of `~/.env`.

## Bitwarden side (done 2026-12-23)

Organization on the EU cloud with Secrets Manager (free), project `k3s-lab`, machine account
`k3s-lab-eso` (read on `k3s-lab`). Secrets: `cloudflare-api-token`, `ts-oauth-client-id`,
`ts-oauth-client-secret`, `alertmanager-slack-webhook`, `hcloud-token`.
