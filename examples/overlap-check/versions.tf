terraform {
  required_version = ">= 1.7.0"

  required_providers {
    alicloud = {
      source  = "aliyun/alicloud"
      version = ">= 1.280.0, < 2.0.0"
    }
  }
}

# 凭证只从环境变量读取；本示例在变量校验阶段就会失败，不会真正调用阿里云 API。
provider "alicloud" {
  region = "cn-hangzhou"
}
