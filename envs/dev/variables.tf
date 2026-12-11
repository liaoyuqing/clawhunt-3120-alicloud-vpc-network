variable "region" {
  description = "阿里云地域 ID"
  type        = string
  default     = "cn-hangzhou"
}

variable "vpc_cidr" {
  description = "dev 环境 VPC 网段，子网由 cidrsubnet 从该网段推导"
  type        = string
  default     = "10.20.0.0/16"
}
