# Platform: Hetzner, network, admin access, k3s, GitOps split

Two CX23 nodes in Hetzner fsn1 on a private network, created by Terraform, hardened and turned into
a k3s cluster by Ansible. Admin access only over Tailscale. Code: `terraform/`, `ansible/harden.yml`,
`ansible/preflight.yml`, `ansible/k3s.yml`, `.github/workflows/ci.yml`.

## Decisions

### 2026-12-22 · Hetzner CX23 in fsn1, two fixed nodes
- **Decision:** CX23 (x86, 4 GB, €5.49/month net) in fsn1, nbg1 as fallback. Two fixed nodes
  (main + worker) from the start; a 0–1 autoscaled worker comes in phase 4.
- **Why:** budget of €12–18/month; x86 avoids Arm image problems.
- **Rejected:** CAX11 (Arm): pricier, Arm image issues, out of stock in hel1.
- **Consequence:** 4 GB per node is the limit that shapes most later decisions (what runs on the
  worker, memory limits, one proxy per app being costly).

### 2026-12-23 · Admin access only over Tailscale
- **Decision:** the Hetzner firewall allows only 80/443 on main; 22 (SSH) and 6443 (Kubernetes API)
  are closed publicly. SSH and kubectl go over Tailscale (MagicDNS name `k3s-lab-main` in the k3s
  `tls-san`). Nodes join with a one-off auth key, tag `tag:k3s`.
- **Why:** no public admin ports at all; Tailscale needs no inbound port (outbound-initiated).
- **Rejected:** public SSH with key-only auth plus fail2ban; a bastion host.
- **Gotcha:** the auth key is single-use and the device name sticks in the tailnet after a destroy
  (see runbooks/rebuild.md #3, #4).

### 2026-12-23 · Firewalls attach by label
- **Decision:** `hcloud_firewall` with label selectors instead of attaching to server IDs.
- **Why:** autoscaled workers that Terraform never sees are covered from creation.

### 2026-12-23 · Node traffic on the private network, no netplan workaround
- **Decision:** k3s `node-ip`/`advertise-address` are the 10.0.1.x addresses; flannel VXLAN runs on
  the private NIC (`enp7s0`). `preflight.yml` refuses to install k3s without a 10.0.1.x address.
- **Why:** node and pod traffic stays off the public interface.
- **Rejected:** a netplan file in cloud-init to force the private NIC up (too much complexity).
- **Gotcha:** Hetzner metadata can return no private network at first boot (main hit this; it still
  runs on a hand-made `/etc/netplan/60-private-network.yaml` until the rebuild). Fix: replace that
  node and rerun.

### 2026-12-23 · k3s, pinned, with built-ins trimmed
- **Decision:** k3s `v1.37.4+k3s1` (install script pinned to the same release). Built-in cloud
  controller and `servicelb` off; `secrets-encryption` on.
- **Why:** k3s fits 4 GB nodes (one process, SQLite instead of etcd). The Hetzner CCM replaces the
  built-in controller; `servicelb` needs that controller and Traefik uses hostPort anyway.
- **Rejected:** kubeadm (more memory and moving parts), RKE2.
- **Gotcha:** until the CCM runs, nodes keep the "uninitialized" taint and normal pods stay Pending.
- **Gotcha:** no scheduler/controller-manager/etcd scrape targets exist (see observability.md).

### 2026-12-23 · Baseline hardening before k3s
- **Decision:** `harden.yml` creates an admin user with key-only SSH and passwordless sudo, hardens
  sshd, and turns off automatic reboots after updates. First run as root, later as the admin user.
- **Why:** a known baseline on every node; no surprise reboots of a 2-node cluster.

### 2026-12-23 · Split of responsibilities: Terraform → Ansible → Argo CD
- **Decision:** Terraform owns cloud resources; Ansible owns hosts and a minimal cluster bootstrap;
  everything inside the cluster is Argo CD from `kubernetes/`.
- **Why:** each tool does what it's good at, and Git is the source of truth for the cluster.
- **Rejected:** Terraform's Kubernetes/Helm providers for cluster contents; Ansible for everything.

### 2026-12-23 · CI runs static checks only
- **Decision:** CI runs terraform fmt/validate, ansible-lint (production profile), kubeconform on
  plain manifests and on every chart rendered with our values, shellcheck on cloud-init, and
  gitleaks. CI never talks to the cluster; Argo CD deploys.
- **Why:** no cluster credentials in GitHub; mistakes are caught before Argo CD syncs them.

### 2026-12-23 · jj instead of git, workspaces for parallel work
- **Decision:** the repo is a colocated jj repo. Parallel agents each work in their own
  `jj workspace` (`../k8s-<name>`), and the change is moved onto `main` and pushed when done.
- **Why:** jj snapshots the working copy automatically, so two agents in one folder would mix their
  changes into one commit.
- **Gotcha:** Terraform state lives only in `/Users/p4radi53/repos/k8s`; never run Terraform from
  another workspace.

### 2026-12-23 · `main` is protected by a repository ruleset; changes land only through PRs
- **Decision:** one repository ruleset `main` (as code: `.github/rulesets/main.json`, applied by
  hand with `.github/rulesets/apply.sh`, which creates or updates by name). Rules: a PR is required
  (0 approvals, squash or rebase merge only), the `ci` jobs `terraform`, `ansible`, `kubernetes`,
  `shell` and `secrets` must pass (pinned to the GitHub Actions app, id 15368, so a status sent
  through the API by anyone else doesn't count; not "strict", so a PR doesn't have to be rebased
  after each bot tag bump), linear history, no force-push, no deletion. The only bypass actor is
  the GitHub Actions app, so the `app.yml` bot keeps pushing its tag bump directly. The admin (the
  user, and agents using the user's credentials) has no bypass.
- **Why:** agents and the user can no longer push unchecked changes to what Argo CD deploys. Rulesets
  are GitHub's current recommendation over classic branch protection: several can be layered, they
  can be in "evaluate" mode, and the UI shows which rule blocked what and every bypass.
- **Rejected:** classic branch protection (older model). Required approvals (you can't approve your
  own PR on a solo repo; companies use 1-2 reviews + CODEOWNERS). Admin bypass, either full or
  PR-only (agents would get it too). Making the bot open a PR with auto-merge instead: PRs opened
  with `GITHUB_TOKEN` don't trigger other workflows, so the required checks would never run without
  a GitHub App or PAT secret. `app / build` as a required check: it is path-filtered, so PRs that
  don't touch `app/` would wait for it forever.
- **Trade-off:** any workflow running on `main` with `contents: write` can push to `main`. Workflows
  only reach `main` through a reviewed PR, and PRs from forks get a read-only token.
- **Break-glass:** Settings → Rules → `main` → Enforcement "Disabled" (audit-logged), fix, re-enable
  (or rerun `apply.sh`).
