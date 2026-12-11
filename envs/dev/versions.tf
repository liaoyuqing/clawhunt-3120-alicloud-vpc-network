terraform {
  required_version = ">= 1.7.0"

  required_providers {
    alicloud = {
      source  = "aliyun/alicloud"
      version = ">= 1.280.0, < 2.0.0"
    }
  }
}

provider "alicloud" {
  region = var.region

  # 访问凭证只从运行环境读取（ALICLOUD_ACCESS_KEY / ALICLOUD_SECRET_KEY，
  # 或 ECS RAM 角色、阿里云 CLI 的 profile），仓库与 tfvars 中不保存任何凭据。
}
