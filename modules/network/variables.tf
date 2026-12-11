# 变量定义与校验
#
# 校验思路（不引入外部模块与第三方 SDK）：
#   1. 用 cidrsubnet(cidr, 0, 0) 把 CIDR 规范化，判断是否为合法 IPv4 前缀；
#   2. 用 cidrhost(cidr, 0) 取网络地址，再拼上 vpc_cidr 的前缀长度做 cidrsubnet(cidr, 0, 0)，
#      结果等于 vpc_cidr 本身即说明该子网完全落在 VPC 内（含前缀长度比较，防止子网比 VPC 还大）；
#   3. 两个子网重叠 <=> 其中较小的那个被较大的那个包含，因此用同一个包含判断做双向检测，
#      一次性覆盖「应用子网之间」「数据子网之间」「应用子网与数据子网之间」三类重叠。

variable "name_prefix" {
  description = "资源名称前缀，用于 VPC、交换机、NAT 网关与 EIP 的 Name/名称字段"
  type        = string
  default     = "member-space"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,30}$", var.name_prefix))
    error_message = "name_prefix 必须以小写字母开头，只含小写字母、数字与连字符，长度 2-31。"
  }
}

variable "env" {
  description = "环境标识，会写入所有资源的 env 标签，同时参与资源命名"
  type        = string
  default     = "dev"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,15}$", var.env))
    error_message = "env 必须以小写字母开头，只含小写字母、数字与连字符，长度 1-16。"
  }
}

variable "vpc_cidr" {
  description = "VPC 网段，默认 10.20.0.0/16；所有子网必须落在该网段内"
  type        = string
  default     = "10.20.0.0/16"

  validation {
    condition = (
      can(cidrsubnet(var.vpc_cidr, 0, 0)) &&
      can(regex("^(\\d{1,3}\\.){3}\\d{1,3}/\\d{1,2}$", var.vpc_cidr)) &&
      tonumber(split("/", var.vpc_cidr)[1]) >= 8 &&
      tonumber(split("/", var.vpc_cidr)[1]) <= 24
    )
    error_message = "vpc_cidr 必须是合法 IPv4 CIDR，前缀长度在 8-24 之间（默认 10.20.0.0/16）。"
  }
}

variable "zones" {
  description = "可用区列表，必须恰好 2 个且互不相同；第 i 个应用/数据子网部署在第 i 个可用区"
  type        = list(string)
  default     = ["cn-hangzhou-h", "cn-hangzhou-i"]

  validation {
    condition     = length(var.zones) == 2 && length(distinct(var.zones)) == 2
    error_message = "zones 必须恰好包含 2 个互不相同的可用区 ID（例如 cn-hangzhou-h 与 cn-hangzhou-i）。"
  }
}

variable "app_subnet_cidrs" {
  description = "应用子网网段列表，长度必须为 2，与 zones 一一对应；只有应用子网配置 SNAT 出网"
  type        = list(string)
  default     = ["10.20.0.0/20", "10.20.16.0/20"]

  validation {
    condition = (
      length(var.app_subnet_cidrs) == 2 &&
      alltrue([for c in var.app_subnet_cidrs : can(cidrsubnet(c, 0, 0))])
    )
    error_message = "app_subnet_cidrs 必须恰好包含 2 个合法 IPv4 CIDR，与 zones 数量一致。"
  }

  validation {
    condition = alltrue([
      for c in var.app_subnet_cidrs : (
        tonumber(split("/", c)[1]) > tonumber(split("/", var.vpc_cidr)[1]) &&
        cidrsubnet(format("%s/%s", cidrhost(c, 0), split("/", var.vpc_cidr)[1]), 0, 0) == cidrsubnet(var.vpc_cidr, 0, 0)
      )
    ])
    error_message = "每个 app_subnet_cidrs 元素都必须完全落在 vpc_cidr 内，且前缀长度大于 vpc_cidr。"
  }

  validation {
    condition = alltrue(flatten([
      for i, a in var.app_subnet_cidrs : [
        for j, b in var.app_subnet_cidrs : (
          i >= j ? true : !(
            (tonumber(split("/", a)[1]) >= tonumber(split("/", b)[1]) &&
            cidrsubnet(format("%s/%s", cidrhost(a, 0), split("/", b)[1]), 0, 0) == cidrsubnet(b, 0, 0)) ||
            (tonumber(split("/", b)[1]) >= tonumber(split("/", a)[1]) &&
            cidrsubnet(format("%s/%s", cidrhost(b, 0), split("/", a)[1]), 0, 0) == cidrsubnet(a, 0, 0))
          )
        )
      ]
    ]))
    error_message = "app_subnet_cidrs 内部存在互相重叠的网段。"
  }
}

variable "data_subnet_cidrs" {
  description = "数据子网网段列表，长度必须为 2，与 zones 一一对应；数据子网不配置 SNAT、不绑定公网 IP"
  type        = list(string)
  default     = ["10.20.128.0/20", "10.20.144.0/20"]

  validation {
    condition = (
      length(var.data_subnet_cidrs) == 2 &&
      alltrue([for c in var.data_subnet_cidrs : can(cidrsubnet(c, 0, 0))])
    )
    error_message = "data_subnet_cidrs 必须恰好包含 2 个合法 IPv4 CIDR，与 zones 数量一致。"
  }

  validation {
    condition = alltrue([
      for c in var.data_subnet_cidrs : (
        tonumber(split("/", c)[1]) > tonumber(split("/", var.vpc_cidr)[1]) &&
        cidrsubnet(format("%s/%s", cidrhost(c, 0), split("/", var.vpc_cidr)[1]), 0, 0) == cidrsubnet(var.vpc_cidr, 0, 0)
      )
    ])
    error_message = "每个 data_subnet_cidrs 元素都必须完全落在 vpc_cidr 内，且前缀长度大于 vpc_cidr。"
  }

  validation {
    # 应用子网 + 数据子网一起做两两互斥检查，防止应用子网与数据子网撞网段
    condition = alltrue(flatten([
      for i, a in concat(var.data_subnet_cidrs, var.app_subnet_cidrs) : [
        for j, b in concat(var.data_subnet_cidrs, var.app_subnet_cidrs) : (
          i >= j ? true : !(
            (tonumber(split("/", a)[1]) >= tonumber(split("/", b)[1]) &&
            cidrsubnet(format("%s/%s", cidrhost(a, 0), split("/", b)[1]), 0, 0) == cidrsubnet(b, 0, 0)) ||
            (tonumber(split("/", b)[1]) >= tonumber(split("/", a)[1]) &&
            cidrsubnet(format("%s/%s", cidrhost(b, 0), split("/", a)[1]), 0, 0) == cidrsubnet(a, 0, 0))
          )
        )
      ]
    ]))
    error_message = "data_subnet_cidrs 与 app_subnet_cidrs 之间、或数据子网彼此之间存在重叠网段。"
  }
}

variable "nat_eip_bandwidth" {
  description = "NAT 网关出网 EIP 的带宽峰值（Mbps），按流量计费"
  type        = number
  default     = 10

  validation {
    condition     = var.nat_eip_bandwidth >= 1 && var.nat_eip_bandwidth <= 200
    error_message = "nat_eip_bandwidth 必须在 1-200 Mbps 之间。"
  }
}

variable "tags" {
  description = "附加到所有资源上的自定义标签，与模块内置的 env/module 标签合并"
  type        = map(string)
  default     = {}
}
