output "network" {
  value = module.network
}

output "platform_lb" {
  value = module.platform.lb
}

output "platform_db" {
  value     = module.platform.db
  sensitive = true
}

output "platform_s3bucket" {
  value = module.platform.s3bucket
}

output "workload" {
  value = module.workload
}
