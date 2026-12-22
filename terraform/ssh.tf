resource "hcloud_ssh_key" "admin" {
  name = "${var.project}-admin"
  # Keep only "<type> <key>": Hetzner drops the trailing comment, which would otherwise force a replace.
  public_key = join(" ", slice(split(" ", trimspace(file(pathexpand(var.ssh_public_key_path)))), 0, 2))
  labels     = local.labels
}
