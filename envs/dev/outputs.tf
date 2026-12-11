output "vpc_id" {
  description = "dev 环境 VPC ID"
  value       = module.network.vpc_id
}

output "app_subnet_ids" {
  description = "dev 环境应用子网交换机 ID 列表"
  value       = module.network.app_subnet_ids
}

output "data_subnet_ids" {
  description = "dev 环境数据子网交换机 ID 列表"
  value       = module.network.data_subnet_ids
}

output "app_subnet_cidrs" {
  description = "dev 环境应用子网网段列表"
  value       = module.network.app_subnet_cidrs
}

output "data_subnet_cidrs" {
  description = "dev 环境数据子网网段列表"
  value       = module.network.data_subnet_cidrs
}

output "nat_eip" {
  description = "dev 环境 NAT 网关出网 EIP"
  value       = module.network.nat_eip
}

output "snat_target_vswitch_ids" {
  description = "dev 环境配置了 SNAT 的交换机 ID 列表（应只包含应用子网）"
  value       = module.network.snat_target_vswitch_ids
}
