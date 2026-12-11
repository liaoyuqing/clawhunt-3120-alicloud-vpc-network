# VPC 网络模块：1 个 VPC + 2 个可用区 x (1 应用子网 + 1 数据子网) + 1 NAT 网关 + 1 EIP
#
# 出网边界：
#   - 仅应用子网（alicloud_vswitch.app）创建 SNAT 条目，经 NAT 网关 + EIP 访问公网；
#   - 数据子网（alicloud_vswitch.data）不创建 SNAT 条目，也不参与任何 EIP 关联，
#     因此数据子网内的实例没有出公网路径。
# 所有资源统一打 env / module 标签，VPC 设置 prevent_destroy 防止误删。

locals {
  common_tags = merge(
    var.tags,
    {
      env    = var.env
      module = "network"
    }
  )
}

resource "alicloud_vpc" "this" {
  vpc_name    = "${var.name_prefix}-${var.env}-vpc"
  cidr_block  = var.vpc_cidr
  description = "会员空间平台 ${var.env} 环境业务 VPC"
  tags        = local.common_tags

  lifecycle {
    # 防误删：VPC 承载全部子网与 NAT，销毁前必须人工确认并临时移除该保护
    prevent_destroy = true
  }
}

resource "alicloud_vswitch" "app" {
  count = length(var.zones)

  vpc_id       = alicloud_vpc.this.id
  cidr_block   = var.app_subnet_cidrs[count.index]
  zone_id      = var.zones[count.index]
  vswitch_name = "${var.name_prefix}-${var.env}-app-${count.index + 1}"
  description  = "应用子网（${var.zones[count.index]}），经 NAT 网关 SNAT 出网"
  tags = merge(local.common_tags, {
    tier = "app"
    zone = var.zones[count.index]
  })
}

resource "alicloud_vswitch" "data" {
  count = length(var.zones)

  vpc_id       = alicloud_vpc.this.id
  cidr_block   = var.data_subnet_cidrs[count.index]
  zone_id      = var.zones[count.index]
  vswitch_name = "${var.name_prefix}-${var.env}-data-${count.index + 1}"
  description  = "数据子网（${var.zones[count.index]}），无 SNAT、无公网 IP"
  tags = merge(local.common_tags, {
    tier = "data"
    zone = var.zones[count.index]
  })
}

resource "alicloud_nat_gateway" "this" {
  vpc_id               = alicloud_vpc.this.id
  nat_gateway_name     = "${var.name_prefix}-${var.env}-nat"
  nat_type             = "Enhanced"
  vswitch_id           = alicloud_vswitch.app[0].id
  payment_type         = "PayAsYouGo"
  internet_charge_type = "PayByLcu"
  description          = "仅承载应用子网 SNAT 出网的 NAT 网关"
  tags                 = local.common_tags
}

resource "alicloud_eip_address" "nat" {
  address_name         = "${var.name_prefix}-${var.env}-nat-eip"
  isp                  = "BGP"
  internet_charge_type = "PayByTraffic"
  payment_type         = "PayAsYouGo"
  bandwidth            = var.nat_eip_bandwidth
  description          = "NAT 网关出网 EIP（唯一公网出口）"
  tags                 = local.common_tags
}

resource "alicloud_eip_association" "nat" {
  allocation_id = alicloud_eip_address.nat.id
  instance_id   = alicloud_nat_gateway.this.id
  instance_type = "Nat"
}

resource "alicloud_snat_entry" "app" {
  count = length(var.app_subnet_cidrs)

  snat_table_id     = alicloud_nat_gateway.this.snat_table_ids
  source_vswitch_id = alicloud_vswitch.app[count.index].id
  snat_ip           = alicloud_eip_address.nat.ip_address
}
