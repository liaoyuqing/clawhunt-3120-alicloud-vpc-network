# terraform test（Terraform >= 1.7）
#
# 交付环境没有阿里云账号与 AK，因此 plan 通过 mock_provider 执行：它仍然是真实的
# terraform plan（走完整的变量校验、表达式求值与计划图构建），只是把 provider 返回的
# 计算属性替换为 mock 值。mock 值在 plan 阶段仍是 unknown，所以：
#   - command = plan 的 run 只断言 plan 期已知的量（资源数量、配置中的 cidr_block、标签、类型）
#   - command = apply 的 run 才断言依赖资源 id / 计算属性 的关系（SNAT 目标交换机集合等）

mock_provider "alicloud" {}

# mock 值默认在 plan 阶段仍是 unknown。为了让 plan 阶段就能断言「哪个交换机进了 SNAT 条目」，
# 这里把依赖的 id / ip_address 在 plan 阶段固定为确定值（override_during = plan）。
override_resource {
  target          = alicloud_vswitch.app[0]
  override_during = plan
  values = {
    id = "vsw-app-0"
  }
}

override_resource {
  target          = alicloud_vswitch.app[1]
  override_during = plan
  values = {
    id = "vsw-app-1"
  }
}

override_resource {
  target          = alicloud_vswitch.data[0]
  override_during = plan
  values = {
    id = "vsw-data-0"
  }
}

override_resource {
  target          = alicloud_vswitch.data[1]
  override_during = plan
  values = {
    id = "vsw-data-1"
  }
}

override_resource {
  target          = alicloud_vpc.this
  override_during = plan
  values = {
    id = "vpc-0"
  }
}

override_resource {
  target          = alicloud_snat_entry.app[0]
  override_during = plan
  values = {
    id = "snat-0"
  }
}

override_resource {
  target          = alicloud_snat_entry.app[1]
  override_during = plan
  values = {
    id = "snat-1"
  }
}

override_resource {
  target          = alicloud_nat_gateway.this
  override_during = plan
  values = {
    id             = "nat-0"
    snat_table_ids = "st-0"
  }
}

override_resource {
  target          = alicloud_eip_address.nat
  override_during = plan
  values = {
    id         = "eip-0"
    ip_address = "mock-eip-ip"
  }
}

override_resource {
  target          = alicloud_eip_association.nat
  override_during = plan
  values = {
    id = "eip-assoc-0"
  }
}

run "plan_shape_and_tags" {
  command = plan

  variables {
    name_prefix       = "member-space"
    env               = "dev"
    vpc_cidr          = "10.20.0.0/16"
    zones             = ["cn-hangzhou-h", "cn-hangzhou-i"]
    app_subnet_cidrs  = ["10.20.0.0/20", "10.20.16.0/20"]
    data_subnet_cidrs = ["10.20.128.0/20", "10.20.144.0/20"]
  }

  assert {
    condition = (
      length(alicloud_vswitch.app) == 2 &&
      length(alicloud_vswitch.data) == 2 &&
      alicloud_nat_gateway.this.id == "nat-0" &&
      alicloud_eip_address.nat.id == "eip-0" &&
      alicloud_eip_association.nat.id == "eip-assoc-0"
    )
    error_message = "计划应创建 2 个应用子网、2 个数据子网、1 个 NAT 网关、1 个 EIP 及其关联"
  }

  assert {
    condition     = length(alicloud_snat_entry.app) == 2
    error_message = "SNAT 条目数必须等于应用子网数 2（数据子网不产生条目）"
  }

  assert {
    condition     = alicloud_vpc.this.cidr_block == "10.20.0.0/16"
    error_message = "VPC 网段必须等于 vpc_cidr 默认值 10.20.0.0/16"
  }

  assert {
    condition = (
      alicloud_vswitch.app[0].cidr_block == "10.20.0.0/20" &&
      alicloud_vswitch.app[1].cidr_block == "10.20.16.0/20" &&
      alicloud_vswitch.data[0].cidr_block == "10.20.128.0/20" &&
      alicloud_vswitch.data[1].cidr_block == "10.20.144.0/20"
    )
    error_message = "4 个交换机的网段必须与入参一致"
  }

  assert {
    condition = (
      alicloud_vpc.this.tags["env"] == "dev" &&
      alicloud_vpc.this.tags["module"] == "network" &&
      alicloud_vswitch.app[0].tags["tier"] == "app" &&
      alicloud_vswitch.data[0].tags["tier"] == "data" &&
      alicloud_nat_gateway.this.tags["module"] == "network"
    )
    error_message = "VPC/交换机/NAT 必须带 env、module 标签，交换机还需带 tier 标签"
  }

  assert {
    condition = (
      alicloud_nat_gateway.this.nat_type == "Enhanced" &&
      alicloud_eip_association.nat.instance_type == "Nat"
    )
    error_message = "NAT 网关应为 Enhanced 型，且唯一的 EIP 关联必须绑定到 NAT 网关（instance_type = Nat）而不是任何交换机"
  }

  assert {
    condition     = alltrue([for z in alicloud_vswitch.app : z.zone_id != null])
    error_message = "应用子网必须落在 2 个不同可用区"
  }

  assert {
    condition     = alicloud_vswitch.app[0].zone_id != alicloud_vswitch.app[1].zone_id
    error_message = "2 个应用子网必须分布在不同可用区"
  }
}

run "plan_snat_only_app_subnets" {
  command = plan

  variables {
    zones             = ["cn-hangzhou-h", "cn-hangzhou-i"]
    app_subnet_cidrs  = ["10.20.0.0/20", "10.20.16.0/20"]
    data_subnet_cidrs = ["10.20.128.0/20", "10.20.144.0/20"]
  }

  assert {
    condition = (
      length(output.app_subnet_ids) == 2 &&
      length(output.data_subnet_ids) == 2 &&
      jsonencode(output.app_subnet_cidrs) == jsonencode(["10.20.0.0/20", "10.20.16.0/20"]) &&
      jsonencode(output.data_subnet_cidrs) == jsonencode(["10.20.128.0/20", "10.20.144.0/20"]) &&
      length(output.snat_entry_ids) == 2 &&
      output.nat_eip != null &&
      output.vpc_id != null
    )
    error_message = "plan 后 6 个必需输出必须齐全且子网网段正确"
  }

  assert {
    condition     = toset(output.snat_target_vswitch_ids) == toset(output.app_subnet_ids)
    error_message = "SNAT 目标交换机集合必须与应用子网集合完全一致"
  }

  assert {
    condition     = length(setintersection(toset(output.snat_target_vswitch_ids), toset(output.data_subnet_ids))) == 0
    error_message = "数据子网不得出现在任何 SNAT 条目中"
  }

  assert {
    condition     = alicloud_eip_association.nat.instance_id == alicloud_nat_gateway.this.id
    error_message = "EIP 必须关联到 NAT 网关实例"
  }

  assert {
    condition = alltrue([
      for d in alicloud_vswitch.data :
      d.id != alicloud_eip_association.nat.instance_id
    ])
    error_message = "数据子网不得绑定公网 IP"
  }

  assert {
    condition = alltrue([
      for e in alicloud_snat_entry.app : e.snat_ip == alicloud_eip_address.nat.ip_address
    ])
    error_message = "所有 SNAT 条目的出口 IP 必须是同一个 NAT EIP"
  }

  assert {
    condition     = alicloud_nat_gateway.this.vswitch_id == alicloud_vswitch.app[0].id
    error_message = "NAT 网关必须挂在应用子网上"
  }
}

run "reject_overlapping_app_and_data" {
  command = plan

  variables {
    app_subnet_cidrs = ["10.20.0.0/20", "10.20.16.0/20"]
    # 10.20.0.0/22 落在第一个应用子网 10.20.0.0/20 内部
    data_subnet_cidrs = ["10.20.0.0/22", "10.20.144.0/20"]
  }

  expect_failures = [var.data_subnet_cidrs]
}

run "reject_overlapping_app_subnets" {
  command = plan

  variables {
    app_subnet_cidrs  = ["10.20.0.0/20", "10.20.8.0/21"]
    data_subnet_cidrs = ["10.20.128.0/20", "10.20.144.0/20"]
  }

  expect_failures = [var.app_subnet_cidrs]
}

run "reject_subnet_outside_vpc" {
  command = plan

  variables {
    vpc_cidr          = "10.20.0.0/16"
    app_subnet_cidrs  = ["10.21.0.0/20", "10.20.16.0/20"]
    data_subnet_cidrs = ["10.20.128.0/20", "10.20.144.0/20"]
  }

  expect_failures = [var.app_subnet_cidrs]
}

run "reject_wrong_zone_count" {
  command = plan

  variables {
    zones = ["cn-hangzhou-h"]
  }

  expect_failures = [var.zones]
}

run "reject_single_data_subnet" {
  command = plan

  variables {
    data_subnet_cidrs = ["10.20.128.0/20"]
  }

  expect_failures = [var.data_subnet_cidrs]
}