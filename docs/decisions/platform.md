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
