output "vpc_id" {
  description = "VPC 实例 ID"
  value       = alicloud_vpc.this.id
}

output "app_subnet_ids" {
  description = "应用子网交换机 ID 列表，顺序与 zones 一致（可经 NAT 出网）"
  value       = alicloud_vswitch.app[*].id
}

output "data_subnet_ids" {
  description = "数据子网交换机 ID 列表，顺序与 zones 一致（无 SNAT、无公网 IP）"
  value       = alicloud_vswitch.data[*].id
}

output "app_subnet_cidrs" {
  description = "应用子网网段列表，顺序与 zones 一致"
  value       = var.app_subnet_cidrs
}

output "data_subnet_cidrs" {
  description = "数据子网网段列表，顺序与 zones 一致"
  value       = var.data_subnet_cidrs
}

output "nat_eip" {
  description = "NAT 网关绑定的弹性公网 IP 地址（唯一公网出口）"
  value       = alicloud_eip_address.nat.ip_address
}

output "nat_gateway_id" {
  description = "NAT 网关实例 ID，SNAT 规则的挂载点"
  value       = alicloud_nat_gateway.this.id
}

output "snat_target_vswitch_ids" {
  description = "配置了 SNAT 出网的交换机 ID 列表，应与 app_subnet_ids 完全一致、与 data_subnet_ids 无交集"
  value       = alicloud_snat_entry.app[*].source_vswitch_id
}

output "snat_entry_ids" {
  description = "应用子网 SNAT 条目 ID 列表，顺序与应用子网一致；数据子网没有对应条目"
  value       = alicloud_snat_entry.app[*].id
}
