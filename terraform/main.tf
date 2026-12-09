data "cloudstack_zone" "default" {
  filter {
    name  = "name"
    value = var.zone_name
  }
}

data "cloudstack_template" "ubuntu" {
  template_filter = "featured"
  filter {
    name  = "name"
    value = var.template_name
  }
}

data "cloudstack_service_offering" "small" {
  filter {
    name  = "name"
    value = var.small_offering
  }
}

data "cloudstack_service_offering" "medium" {
  filter {
    name  = "name"
    value = var.medium_offering
  }
}

locals {
  docker_init = <<-EOT
    #cloud-config
    users:
      - default
      - name: ubuntu
        ssh_authorized_keys:
          - ${var.ssh_public_key}
    write_files:
      - path: /etc/ssh/sshd_config.d/01-hardening.conf
        permissions: "0644"
        content: |
          PasswordAuthentication no
          KbdInteractiveAuthentication no
          PermitRootLogin no
          PubkeyAuthentication yes
    package_update: true
    packages:
      - ca-certificates
      - curl
      - gnupg
    runcmd:
      - sshd -t && (systemctl reload ssh || systemctl reload sshd || systemctl restart ssh || true)
      - curl -fsSL https://get.docker.com | sh
      - usermod -aG docker ubuntu
      - systemctl enable --now docker
  EOT
}

# 1. Load Balancer + Frontend + Monitoring VM (Small: 1 vCPU, 2GB)
resource "cloudstack_instance" "lb_fe" {
  name             = "${var.project_prefix}-lb-fe"
  service_offering = data.cloudstack_service_offering.small.id
  template         = data.cloudstack_template.ubuntu.id
  zone             = data.cloudstack_zone.default.id
  network_id       = var.network_id
  user_data        = base64encode(local.docker_init)
  expunge          = true
}

# 2. Redundant App VMs: BE (FastAPI) + CORE (gRPC) + TUTOR (gRPC) (Small x2: 2 vCPU, 4GB)
resource "cloudstack_instance" "app" {
  count            = var.app_count
  name             = "${var.project_prefix}-app-0${count.index + 1}"
  service_offering = data.cloudstack_service_offering.small.id
  template         = data.cloudstack_template.ubuntu.id
  zone             = data.cloudstack_zone.default.id
  network_id       = var.network_id
  user_data        = base64encode(local.docker_init)
  expunge          = true
}

# 3. Data Tier VM: PostgreSQL + Redis (Medium: 2 vCPU, 4GB)
resource "cloudstack_instance" "data" {
  name             = "${var.project_prefix}-data-01"
  service_offering = data.cloudstack_service_offering.medium.id
  template         = data.cloudstack_template.ubuntu.id
  zone             = data.cloudstack_zone.default.id
  network_id       = var.network_id
  user_data        = base64encode(local.docker_init)
  expunge          = true
}
