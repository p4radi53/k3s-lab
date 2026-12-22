# Spread placement: Hetzner puts each node on a different physical host, so one
# hardware failure can't take out both. Free.
resource "hcloud_placement_group" "nodes" {
  name   = var.project
  type   = "spread"
  labels = local.labels
}

locals {
  nodes = {
    main = {
      role       = "main"
      private_ip = "10.0.1.10"
      user_data = templatefile("${path.module}/cloud-init/main.sh.tftpl", {
        hostname           = "${var.project}-main"
        tailscale_version  = var.tailscale_version
        tailscale_auth_key = var.tailscale_auth_key
      })
    }
    worker-1 = {
      role       = "worker"
      private_ip = "10.0.1.20"
      # No first-boot script: Hetzner sets the hostname; Ansible does the rest via main.
      user_data = null
    }
  }
}

resource "hcloud_server" "node" {
  for_each = local.nodes

  name               = "${var.project}-${each.key}"
  server_type        = var.server_type
  image              = var.image
  location           = var.location
  placement_group_id = hcloud_placement_group.nodes.id
  ssh_keys           = [hcloud_ssh_key.admin.id]
  user_data          = each.value.user_data

  # Firewalls attach automatically through these labels (see firewall.tf).
  labels = merge(local.labels, { role = each.value.role })

  # Public IPs are needed for outbound traffic (packages, container images).
  # Inbound is limited by the firewalls.
  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }

  network {
    subnet_id = hcloud_network_subnet.nodes.id
    ip        = each.value.private_ip
    # Explicit empty list: otherwise every plan shows a spurious detach/re-attach.
    alias_ips = []
  }

  lifecycle {
    # cloud-init only runs on first boot. Changing it (e.g. a new Tailscale key)
    # must not destroy a running node. Rebuild explicitly with -replace instead.
    ignore_changes = [user_data, ssh_keys, image]
  }
}
