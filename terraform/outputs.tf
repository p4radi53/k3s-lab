output "nodes" {
  description = "Node addresses. SSH to main via Tailscale (hostname k3s-lab-main); to workers via ProxyJump."
  value = {
    for name, s in hcloud_server.node : name => {
      public_ipv4 = s.ipv4_address
      private_ip  = one(s.network[*].ip)
    }
  }
}
