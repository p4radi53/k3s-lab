# Private network for all node-to-node traffic (k3s, flannel, etcd, kubelet).
resource "hcloud_network" "main" {
  name     = var.project
  ip_range = "10.0.0.0/16"
  labels   = local.labels
}

resource "hcloud_network_subnet" "nodes" {
  network_id   = hcloud_network.main.id
  type         = "cloud"
  network_zone = var.network_zone
  ip_range     = "10.0.1.0/24"
}
