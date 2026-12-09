output "lb_fe_ip" {
  description = "Private/Shared IP of LB & Frontend VM"
  value       = cloudstack_instance.lb_fe.ip_address
}

output "app_ips" {
  description = "Private/Shared IPs of App (BE+CORE+TUTOR) VMs"
  value       = cloudstack_instance.app[*].ip_address
}

output "data_ip" {
  description = "Private/Shared IP of Data (PostgreSQL+Redis) VM"
  value       = cloudstack_instance.data.ip_address
}
