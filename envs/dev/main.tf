# dev 环境调用示例：4 个子网全部由 cidrsubnet 从 vpc_cidr 推导，避免手写网段出错。
#   /16 -> /20：应用子网取第 0、1 块（10.20.0.0/20、10.20.16.0/20）
#               数据子网取第 8、9 块（10.20.128.0/20、10.20.144.0/20）
locals {
  zones = ["cn-hangzhou-h", "cn-hangzhou-i"]

  app_subnet_cidrs = [
    cidrsubnet(var.vpc_cidr, 4, 0),
    cidrsubnet(var.vpc_cidr, 4, 1),
  ]

  data_subnet_cidrs = [
    cidrsubnet(var.vpc_cidr, 4, 8),
    cidrsubnet(var.vpc_cidr, 4, 9),
  ]
}

module "network" {
  source = "../../modules/network"

  name_prefix = "member-space"
  env         = "dev"
  vpc_cidr    = var.vpc_cidr
  zones       = local.zones

  app_subnet_cidrs  = local.app_subnet_cidrs
  data_subnet_cidrs = local.data_subnet_cidrs

  nat_eip_bandwidth = 10

  tags = {
    owner       = "platform-infra"
    cost_center = "member-space-dev"
  }
}
