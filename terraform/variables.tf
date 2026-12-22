variable "project" {
  description = "Name prefix and label for all resources."
  type        = string
  default     = "k3s-lab"
}

variable "location" {
  description = "Hetzner location (fsn1, nbg1 or hel1; all in eu-central)."
  type        = string
  default     = "fsn1"
}

variable "network_zone" {
  description = "Network zone of the subnet; must match the location."
  type        = string
  default     = "eu-central"
}

variable "ssh_public_key_path" {
  description = "Public key installed on all servers."
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "server_type" {
  description = "Hetzner server type for all nodes (CX23: x86, 2 vCPU, 4 GB)."
  type        = string
  default     = "cx23"
}

variable "image" {
  description = "OS image for all nodes."
  type        = string
  default     = "ubuntu-24.04"
}

variable "tailscale_version" {
  description = "Pinned Tailscale package version installed on the main node."
  type        = string
  default     = "1.106.6"
}

variable "tailscale_auth_key" {
  description = "One-off, pre-approved Tailscale auth key tagged tag:k3s. Set via TF_VAR_tailscale_auth_key; never commit."
  type        = string
  sensitive   = true

  validation {
    condition     = startswith(var.tailscale_auth_key, "tskey-auth-")
    error_message = "tailscale_auth_key must be a Tailscale auth key (starts with tskey-auth-)."
  }
}
