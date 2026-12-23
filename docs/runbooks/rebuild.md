# Rebuild runbook (step 6: destroy and rebuild from Git)

Goal: prove the whole lab comes back from this repo plus a few secrets. **Not run yet.**
Destroying wipes the cluster and everything in it (Prometheus/Loki data, PVCs). Don't start
while other work is running against the cluster.

Reviewed 2026-12-23 against `terraform/`, `terraform/cloud-init/main.sh.tftpl`, `ansible/`
and the live cluster.

## Gaps a fresh rebuild would hit

| # | Gap | Impact | Proposed fix |
|---|-----|--------|--------------|
| 1 | **Main's public IPv4 changes.** DNS (`*.lab.p4radi53.com`, Cloudflare, managed by hand) points at 167.233.193.253. Terraform doesn't own a Primary IP, so destroy releases the address. | HTTPS is down until DNS is updated. cert-manager's HTTP-01 attempts fail meanwhile and count toward Let's Encrypt's failed-validation limit (5 per hostname per hour). | Add `hcloud_primary_ip` (ipv4, `auto_delete = false`, `lifecycle { prevent_destroy = true }`) and attach it with `public_net { ipv4 = ... }`. The IP then outlives the servers. An unattached Primary IP is billed on its own, so check Hetzner's price. Without this: update the Cloudflare A record **before** running `bootstrap.yml`. |
| 2 | **Private NIC race.** Hetzner metadata can return no private network at first boot (main hit this). Main currently works only because of a hand-made `/etc/netplan/60-private-network.yaml`, which a rebuild removes. | `preflight.yml` fails (by design) and k3s is not installed. | You decided against a netplan workaround. Runbook answer: if preflight reports the private IP missing, `terraform apply -replace='hcloud_server.node["<name>"]'` that node and rerun. Optional, untested: an Ansible task that reboots the node once and checks again before failing. |
| 3 | **Tailscale device name taken.** The old `k3s-lab-main` device stays in the tailnet after destroy. | The new node becomes `k3s-lab-main-1`. The inventory, MagicDNS name, k3s `tls-san` and kubeconfig all stop matching. | Remove the old device in the Tailscale admin console **after destroy, before apply**. |
| 4 | **Auth key spent.** The key in `TF_VAR_tailscale_auth_key` is one-off and already used. | `tailscale up` fails in cloud-init; main is unreachable (no public SSH). | Create a new one-off, pre-approved key tagged `tag:k3s`, valid for about 1 hour, and export it only in the shell that runs apply. |
| 5 | **cloud-init script has never run for real.** On first boot, `apt-daily`/unattended-upgrades can hold the apt lock. With `set -e`, `apt-get` then aborts the script and Tailscale is never installed. | Same as #4: main unreachable. Debug only through the Hetzner web console or rescue system (`/var/log/cloud-init-output.log`). | Make apt wait for the lock: `apt-get -o DPkg::Lock::Timeout=300 ...` (check that it also covers `apt-get update` on 24.04), or add a short retry loop. Pinned `tailscale=1.106.6` is still in the repo (checked 2026-12-23). |
| 6 | **SSH host keys change.** | Ansible stops with "REMOTE HOST IDENTIFICATION HAS CHANGED". | `ssh-keygen -R k3s-lab-main; ssh-keygen -R 10.0.1.20` (plus any IP entries) before the first playbook run. |
| 7 | **Orphaned Hetzner volumes.** `hcloud-volumes` has `reclaimPolicy: Delete`, but the CSI driver can only delete a volume while the cluster is alive. | Volumes survive `terraform destroy` and keep costing money. | Before destroy: `kubectl get pvc -A` and delete PVCs whose data you don't need, or afterwards remove leftovers with `hcloud volume list` / `hcloud volume delete`. Back up anything worth keeping first (phase 3 backups). |
| 8 | **Let's Encrypt prod limit.** Each rebuild issues a new prod cert for `demo.lab.p4radi53.com` (5 duplicates/week). Two were issued on 2026-12-23. | One rebuild is fine; repeated rebuilds in a week are not. | Switch the demo Ingress to `letsencrypt-staging` while testing rebuilds, or keep it to one rebuild per week. |
| 9 | **Operator devices taken.** The Tailscale operator's devices (`k3s-lab-operator`, `k3s-lab-ingress-int`) stay in the tailnet after destroy; their state Secrets die with the cluster. | New devices register as `k3s-lab-operator-1` / `k3s-lab-ingress-int-1`. | Remove both devices in the admin console together with `k3s-lab-main` (#3). |
| 10 | **Internal ingress IP changes.** `*.int.lab.p4radi53.com` (Cloudflare, by hand) points at the tailnet IP of `traefik-internal`'s Service, which is new after a rebuild. | Internal UIs (Grafana) don't resolve to the new proxy. The wildcard cert is unaffected (DNS-01 needs no reachable host). | After Argo CD is up: `kubectl -n traefik-internal get svc traefik-internal -o jsonpath='{.status.loadBalancer.ingress[0].ip}'` and update the record (DNS only, not proxied). |

Already fine: Terraform `ignore_changes = [user_data]` means a new auth key doesn't touch a live
node. The demo image on ghcr.io is public (no pull secret). CI never talks to the cluster.
Argo CD and all apps come back from Git through `bootstrap.yml`. It recreates the `hcloud` Secret
from `HCLOUD_TOKEN` and the Bitwarden machine account token from `BWS_ACCESS_TOKEN`; External
Secrets then pulls the rest from Bitwarden (Cloudflare, the Tailscale OAuth client, which is
reusable unlike the node auth key in #4, and the Slack webhook). If Bitwarden is down, those wait;
`~/.env` still holds copies.
k3s join token, secrets-encryption key and Argo CD admin password are simply regenerated.

## Procedure (after the fixes above are decided)

Run from `/Users/p4radi53/repos/k8s` (the Terraform state lives there only, never in another
workspace).

1. **Pre-checks.** `kubectl get pvc -A` (see #7); make sure nothing else is working on the
   cluster; note the cert count this week (see #8).
2. **Plan the destroy.** `terraform plan -destroy`. Review it, and the cost change, with the user
   before applying.
3. **Destroy.** `terraform destroy`.
4. **Tailscale.** Delete the old `k3s-lab-main`, `k3s-lab-operator` and `k3s-lab-ingress-int` devices
   (#3, #9) and create a new auth key (#4).
5. **DNS.** Without fix #1: wait for apply, then point the Cloudflare A record at the new main IP.
6. **Apply.** `terraform plan` → review → `terraform apply` (HCLOUD_TOKEN and the auth key
   loaded only for that command).
7. **Wait for main in the tailnet.** `tailscale ping k3s-lab-main`. If it never shows up, see #5.
8. **Host keys.** Clear the stale ones (#6).
9. **Ansible.**
   - `ansible-playbook harden.yml -e ansible_user=root`
   - `ansible-playbook preflight.yml` (on a private-IP failure, see #2)
   - `ansible-playbook k3s.yml`
   - `HCLOUD_TOKEN=... BWS_ACCESS_TOKEN=... ansible-playbook bootstrap.yml`
     (both from `~/.env`, loaded as in the playbook header)
10. **Verify.**
    - `kubectl get nodes` shows 2 Ready.
    - `kubectl -n argocd get applications` shows all Synced/Healthy.
    - `kubectl get clustersecretstore bitwarden` is Ready and `kubectl get externalsecret -A` shows
      every one SecretSynced.
    - `kubectl -n demo get certificate` shows Ready.
    - `curl -sI http://demo.lab.p4radi53.com/` returns 308 to https; HTTPS returns 200.
    - `hcloud volume list` shows no orphans.
    - `kubectl -n tailscale get pods` shows the operator and the `ts-traefik-internal-*` proxy
      Running; update `*.int.lab` (#10); `kubectl -n traefik-internal get certificate` shows Ready;
      https://grafana.int.lab.p4radi53.com opens.
