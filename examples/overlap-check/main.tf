# 负向示例：数据子网 CIDR 与应用子网重叠，terraform plan 必须在变量校验阶段失败。
#
#   app_subnet_cidrs[0] = 10.20.0.0/20
#   data_subnet_cidrs[0] = 10.20.0.0/22  -> 落在 10.20.0.0/20 内部，应被 validation 拒绝
#
# 复现：
#   terraform init
#   terraform plan        # 期望：Error: Invalid value for variable "data_subnet_cidrs"

module "network" {
  source = "../../modules/network"

  name_prefix = "overlap-demo"
  env         = "demo"
  vpc_cidr    = "10.20.0.0/16"
  zones       = ["cn-hangzhou-h", "cn-hangzhou-i"]

  app_subnet_cidrs  = ["10.20.0.0/20", "10.20.16.0/20"]
  data_subnet_cidrs = ["10.20.0.0/22", "10.20.144.0/20"]
}
