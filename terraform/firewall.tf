# Hetzner firewalls filter only the public interface; private-network traffic is not affected.
# Anything not listed is dropped, including 22 (SSH) and 6443 (Kubernetes API):
# admin access goes over Tailscale only (outbound-initiated, needs no inbound port).
#
# Firewalls attach by label, so every server with matching labels is covered from creation,
# including autoscaled workers that Terraform never sees.

# Main node: serves Traefik on 80/443.
resource "hcloud_firewall" "main" {
  name   = "${var.project}-main"
  labels = local.labels

  rule {
    description = "HTTP"
    direction   = "in"
    protocol    = "tcp"
    port        = "80"
    source_ips  = ["0.0.0.0/0", "::/0"]
  }

  rule {
    description = "HTTPS"
    direction   = "in"
    protocol    = "tcp"
    port        = "443"
    source_ips  = ["0.0.0.0/0", "::/0"]
  }

  rule {
    description = "ICMP (ping, path MTU discovery)"
    direction   = "in"
    protocol    = "icmp"
    source_ips  = ["0.0.0.0/0", "::/0"]
  }

  apply_to {
    label_selector = "project=${var.project},role=main"
  }
}

# Workers: nothing inbound from the internet except ping.
resource "hcloud_firewall" "worker" {
  name   = "${var.project}-worker"
  labels = local.labels

  rule {
    description = "ICMP (ping, path MTU discovery)"
    direction   = "in"
    protocol    = "icmp"
    source_ips  = ["0.0.0.0/0", "::/0"]
  }

  apply_to {
    label_selector = "project=${var.project},role=worker"
  }
}
