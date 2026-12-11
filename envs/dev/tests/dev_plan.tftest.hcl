# dev 环境层的 plan 断言：确认 envs/dev 的调用真的产出了
#   应用子网 2 个（10.20.0.0/20、10.20.16.0/20）
#   数据子网 2 个（10.20.128.0/20、10.20.144.0/20）
#   且 SNAT 目标交换机集合 == 应用子网集合，与数据子网交集为空。
# 无云凭证，provider 走 mock_provider；依赖的 id 用 override_during = plan 固定在 plan 阶段已知。
mock_provider "alicloud" {}

override_resource {
  target          = module.network.alicloud_vswitch.app[0]
  override_during = plan
  values = {
    id = "vsw-app-0"
  }
}

override_resource {
  target          = module.network.alicloud_vswitch.app[1]
  override_during = plan
  values = {
    id = "vsw-app-1"
  }
}

override_resource {
  target          = module.network.alicloud_vswitch.data[0]
  override_during = plan
  values = {
    id = "vsw-data-0"
  }
}

override_resource {
  target          = module.network.alicloud_vswitch.data[1]
  override_during = plan
  values = {
    id = "vsw-data-1"
  }
}

override_resource {
  target          = module.network.alicloud_vpc.this
  override_during = plan
  values = {
    id = "vpc-0"
  }
}

override_resource {
  target          = module.network.alicloud_nat_gateway.this
  override_during = plan
  values = {
    id             = "nat-0"
    snat_table_ids = "st-0"
  }
}

override_resource {
  target          = module.network.alicloud_eip_address.nat
  override_during = plan
  values = {
    id         = "eip-0"
    ip_address = "mock-eip-ip"
  }
}

override_resource {
  target          = module.network.alicloud_eip_association.nat
  override_during = plan
  values = {
    id = "eip-assoc-0"
  }
}

override_resource {
  target          = module.network.alicloud_snat_entry.app[0]
  override_during = plan
  values = {
    id = "snat-0"
  }
}

override_resource {
  target          = module.network.alicloud_snat_entry.app[1]
  override_during = plan
  values = {
    id = "snat-1"
  }
}

run "dev_plan_only_app_subnets_are_snat_targets" {
  command = plan

  assert {
    condition = (
      length(module.network.app_subnet_ids) == 2 &&
      length(module.network.data_subnet_ids) == 2
    )
    error_message = "dev 环境应有 2 个应用子网与 2 个数据子网"
  }

  assert {
    condition     = jsonencode(module.network.app_subnet_cidrs) == jsonencode(["10.20.0.0/20", "10.20.16.0/20"])
    error_message = "应用子网网段应由 cidrsubnet 从 10.20.0.0/16 推导为 10.20.0.0/20 与 10.20.16.0/20"
  }

  assert {
    condition     = jsonencode(module.network.data_subnet_cidrs) == jsonencode(["10.20.128.0/20", "10.20.144.0/20"])
    error_message = "数据子网网段应由 cidrsubnet 从 10.20.0.0/16 推导为 10.20.128.0/20 与 10.20.144.0/20"
  }

  assert {
    condition     = length(module.network.snat_entry_ids) == 2
    error_message = "dev 环境应只有 2 条 SNAT 条目（对应 2 个应用子网）"
  }

  assert {
    condition     = toset(module.network.snat_target_vswitch_ids) == toset(module.network.app_subnet_ids)
    error_message = "dev 环境配置 SNAT 的交换机必须恰好是应用子网"
  }

  assert {
    condition     = length(setintersection(toset(module.network.snat_target_vswitch_ids), toset(module.network.data_subnet_ids))) == 0
    error_message = "dev 环境数据子网不得出现在 SNAT 目标中"
  }
}