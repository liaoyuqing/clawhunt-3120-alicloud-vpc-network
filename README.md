# Terraform 阿里云 VPC 网络模块（应用子网 / 数据子网 / NAT 出网）

一套可直接复用的 `modules/network` Terraform 模块：创建 1 个 VPC、2 个可用区 ×（应用子网 + 数据子网）、
1 个 NAT 网关 + 1 个 EIP，并且**只给应用子网配置 SNAT 出网**，数据子网没有任何公网出口。

```
VPC 10.20.0.0/16
├── cn-hangzhou-h
│   ├── app  10.20.0.0/20    -> SNAT -> NAT 网关 -> EIP
│   └── data 10.20.128.0/20  -> 无 SNAT、无公网 IP
└── cn-hangzhou-i
    ├── app  10.20.16.0/20   -> SNAT -> NAT 网关 -> EIP
    └── data 10.20.144.0/20  -> 无 SNAT、无公网 IP
```

## 依赖与运行环境

| 组件 | 版本要求 | 说明 |
| --- | --- | --- |
| Terraform | >= 1.7.0 | 需要 1.7+ 才支持 `terraform test` 与 `mock_provider` |
| alicloud provider | >= 1.280.0, < 2.0.0 | `aliyun/alicloud`，本仓库实测 1.294.0 |
| Python | >= 3.9 | 仅 `scripts/` 下的断言脚本使用，无第三方依赖 |
| tflint | 0.66.0（可选） | 内置 terraform ruleset 即可，无需插件 |

国内网络拉取 provider 较慢时，可在 `~/.terraformrc` 配置阿里云镜像后执行 `terraform init`：

```hcl
provider_installation {
  network_mirror {
    url = "https://mirrors.aliyun.com/terraform/"
    include = ["registry.terraform.io/*/*"]
  }
}
```

## 目录结构

```
modules/network/          模块本体（VPC、交换机、NAT、EIP、SNAT、变量校验、输出）
envs/dev/                 dev 环境调用示例（子网由 cidrsubnet 从 vpc_cidr 推导）
examples/overlap-check/   负向示例：故意传入重叠 CIDR，plan 必须报变量校验错误
scripts/plan_assert.py    对 terraform plan -json 存档做结构断言
scripts/readme_check.py   校验本 README 是否覆盖全部变量与输出
evidence/                 真实命令输出存档（含 EXIT_CODE）
```

## 快速开始

```bash
cd envs/dev
terraform init
terraform validate
terraform plan            # 需要可用的阿里云凭证；无凭证时 plan 会在 provider 配置阶段报错
terraform apply
```

凭证只从环境变量读取（`ALICLOUD_ACCESS_KEY` / `ALICLOUD_SECRET_KEY` / `ALICLOUD_REGION`），
仓库与 tfvars 中不保存任何密钥。`.terraform.lock.hcl` 未入库（不同平台的 provider 校验和不同），
首次 `terraform init` 会本地生成。

### 无云凭证时如何验证

本模块的自动化测试用 Terraform 1.7+ 的 `mock_provider` 执行真实的 plan：

```bash
cd modules/network && terraform init -backend=false && terraform test
cd envs/dev        && terraform init -backend=false && terraform test
```

`mock_provider` 只替换 provider 返回的计算属性，变量校验、表达式求值、计划图构建仍然真实执行；
依赖 id 的断言通过测试文件里的 `override_resource { override_during = plan }` 把 id 固定为确定值，
从而能在 plan 阶段断言「哪个交换机进了 SNAT 条目」。

plan 存档（`evidence/plan-dev.json`）来自真实 `terraform plan -out` + `terraform show -json`：
plan 阶段不调用云 API，因此用占位凭证即可执行，所有资源 id 显示为 known after apply。
结构断言由 `scripts/plan_assert.py` 完成：

```bash
python scripts/plan_assert.py evidence/plan-dev.json
```

## 变量

| 变量名 | 类型 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `name_prefix` | `string` | `"member-space"` | 资源名称前缀，用于 VPC、交换机、NAT 网关与 EIP 的名称字段；小写字母开头，2-31 位 |
| `env` | `string` | `"dev"` | 环境标识，写入所有资源的 `env` 标签并参与命名；小写字母开头，1-16 位 |
| `vpc_cidr` | `string` | `"10.20.0.0/16"` | VPC 网段，所有子网必须落在其内；前缀长度 8-24 |
| `zones` | `list(string)` | `["cn-hangzhou-h","cn-hangzhou-i"]` | 可用区列表，必须恰好 2 个且互不相同 |
| `app_subnet_cidrs` | `list(string)` | `["10.20.0.0/20","10.20.16.0/20"]` | 应用子网网段，长度 2，与 zones 一一对应；只有应用子网配置 SNAT |
| `data_subnet_cidrs` | `list(string)` | `["10.20.128.0/20","10.20.144.0/20"]` | 数据子网网段，长度 2，与 zones 一一对应；不配置 SNAT、不绑定公网 IP |
| `nat_eip_bandwidth` | `number` | `10` | NAT 出网 EIP 的带宽峰值（Mbps），按流量计费，1-200 |
| `tags` | `map(string)` | `{}` | 附加到所有资源的自定义标签，与内置 `env`/`module` 标签合并 |

变量校验（`validation`）覆盖：

1. 子网 CIDR 必须是合法 IPv4 前缀，且前缀长度大于 `vpc_cidr`、完全落在 `vpc_cidr` 内（用 `cidrsubnet` 规范化后比较网络地址）；
2. 应用子网之间、数据子网之间、应用子网与数据子网之间**两两不重叠**；
3. `zones` 必须恰好 2 个且互不相同；`app_subnet_cidrs`/`data_subnet_cidrs` 长度必须为 2。

## 输出

| 输出名 | 类型 | 说明 |
| --- | --- | --- |
| `vpc_id` | `string` | VPC 实例 ID |
| `app_subnet_ids` | `list(string)` | 应用子网交换机 ID 列表，顺序与 `zones` 一致（可经 NAT 出网） |
| `data_subnet_ids` | `list(string)` | 数据子网交换机 ID 列表，顺序与 `zones` 一致（无 SNAT、无公网 IP） |
| `app_subnet_cidrs` | `list(string)` | 应用子网网段列表，顺序与 `zones` 一致 |
| `data_subnet_cidrs` | `list(string)` | 数据子网网段列表，顺序与 `zones` 一致 |
| `nat_eip` | `string` | NAT 网关绑定的弹性公网 IP（唯一公网出口） |
| `nat_gateway_id` | `string` | NAT 网关实例 ID，SNAT 规则的挂载点 |
| `snat_target_vswitch_ids` | `list(string)` | 配置了 SNAT 的交换机 ID，应等于 `app_subnet_ids`、与 `data_subnet_ids` 无交集 |
| `snat_entry_ids` | `list(string)` | 应用子网 SNAT 条目 ID，顺序与应用子网一致；数据子网没有对应条目 |

## 环境隔离设计

- **只有应用子网能出公网**：`alicloud_snat_entry` 的 `count` 等于 `length(var.app_subnet_cidrs)`，
  `source_vswitch_id` 只引用 `alicloud_vswitch.app`；数据子网既不建 SNAT 条目，也不参与任何 EIP 关联，
  因此数据子网内的实例没有任何出公网路径（需要访问公网时只能走应用子网的代理/网关）。
- **唯一公网入口**：1 个 EIP 通过 `alicloud_eip_association` 绑定到 NAT 网关（`instance_type = "Nat"`），
  两个应用子网共用同一个出口 IP，便于对端做白名单。
- **防误删**：VPC 设置了 `lifecycle { prevent_destroy = true }`，销毁环境前必须人工确认并临时移除该保护。
- **统一标签**：所有资源合并 `env`、`module = "network"` 与调用方传入的 `tags`；交换机额外带 `tier = app|data` 与 `zone`。

## 子网替换与回滚

### 场景一：只替换某个可用区的子网网段（不重建 VPC）

1. 修改 `envs/dev/main.tf` 里 `local.app_subnet_cidrs` 或 `local.data_subnet_cidrs` 中对应下标的
   `cidrsubnet(var.vpc_cidr, 4, N)` 的 `N`（窗口 0-15，避开已用块：0、1、8、9）；
2. `terraform plan` 确认变更仅为该可用区的一个 `alicloud_vswitch`（交换机 CIDR 变更属于**重建**，
   该子网内实例会随交换机重建而受影响，需先迁走实例）；
3. 确认无误后 `terraform apply`；
4. 回滚：把 `N` 改回原值，重新 `plan/apply`。若交换机已被重建，回滚同样会重建交换机，
   请先把实例迁回。

### 场景二：调整应用/数据子网的划分（不改 VPC 网段）

1. 只需同步修改 `app_subnet_cidrs` 与 `data_subnet_cidrs`（保持各自的长度 2、互不重叠、落在 `vpc_cidr` 内），
   `validation` 会在 plan 阶段拦截重叠与越界；
2. `terraform plan` 会显示哪些交换机被重建；SNAT 条目随应用子网数量自动增减；
3. 回滚：恢复变量原值后重新 apply。

### 场景三：整环境销毁

1. 先 `terraform destroy` 会因 VPC 的 `prevent_destroy` 被拒绝（这是预期行为）；
2. 确认要销毁后，临时删除 `modules/network/main.tf` 中 VPC 的 `lifecycle { prevent_destroy = true }`；
3. `terraform destroy`，销毁顺序为 SNAT 条目 → EIP 关联 → NAT 网关 → EIP → 交换机 → VPC；
4. 销毁完成后**务必把 `prevent_destroy = true` 加回**，提交回滚。

## 测试与证据

| 证据文件 | 内容 |
| --- | --- |
| `evidence/01-terraform-version.log` | `terraform version` |
| `evidence/02-validate-module.log` | `modules/network` 的 `terraform validate` |
| `evidence/03-validate-dev.log` | `envs/dev` 的 `terraform validate` |
| `evidence/04-tflint.log` | tflint 0.66.0 全仓扫描（内置 terraform ruleset） |
| `evidence/05-terraform-test-module.log` | 模块级 `terraform test`（7 个 run：结构、SNAT 映射、6 个负向校验） |
| `evidence/06-terraform-test-dev.log` | dev 环境级 `terraform test` |
| `evidence/07-plan-dev-text.log` | dev 环境真实 `terraform plan` 文本 |
| `evidence/08-plan-dev-show.log` | 同一 plan 文件的 `terraform show` 存档 |
| `evidence/09-plan-dev.json` | 同一 plan 文件的 JSON 存档（供脚本断言） |
| `evidence/10-plan-overlap-fail.log` | 重叠 CIDR 时 plan 失败的真实输出 |
| `evidence/11-plan-assert.log` | `scripts/plan_assert.py` 对 plan JSON 的 10 项断言 |
| `evidence/12-readme-check.log` | `scripts/readme_check.py` 对本 README 的覆盖检查 |

复跑全部检查：

```bash
cd modules/network && terraform init -backend=false && terraform validate && terraform test
cd ../../envs/dev && terraform init -backend=false && terraform validate && terraform test
cd ../.. && python scripts/plan_assert.py evidence/09-plan-dev.json
cd envs/dev && terraform plan -no-color -input=false -out=/tmp/plan.bin && terraform show -json /tmp/plan.bin > ../../evidence/09-plan-dev.json
```
