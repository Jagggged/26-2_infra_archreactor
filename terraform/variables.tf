variable "api_url" {
  description = "Solid Cloud (CloudStack) API endpoint URL"
  type        = string
  default     = "https://dku.kloud.zone/client/api"
}

variable "api_key" {
  description = "Solid Cloud API Key"
  type        = string
  sensitive   = true
}

variable "secret_key" {
  description = "Solid Cloud Secret Key"
  type        = string
  sensitive   = true
}

variable "zone_name" {
  description = "CloudStack Zone name"
  type        = string
  default     = "DKU"
}

variable "template_name" {
  description = "VM OS template name"
  type        = string
  default     = "Ubuntu_24.04"
}

variable "network_id" {
  description = "Shared Network UUID"
  type        = string
}

variable "small_offering" {
  description = "Service offering for LB and App VMs (1 vCPU, 2GB RAM)"
  type        = string
  default     = "Small"
}

variable "medium_offering" {
  description = "Service offering for Data VM (2 vCPU, 4GB RAM)"
  type        = string
  default     = "Medium"
}

variable "app_count" {
  description = "Number of redundant App (BE+CORE+TUTOR) VMs"
  type        = number
  default     = 2
}

variable "project_prefix" {
  description = "Prefix for VM names"
  type        = string
  default     = "archreactor"
}

variable "ssh_public_key" {
  description = "SSH public key injected into VMs via cloud-init"
  type        = string
}
