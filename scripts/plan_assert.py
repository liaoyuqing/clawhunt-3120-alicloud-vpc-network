"""对真实 terraform plan 的 JSON 存档做 AC2 结构断言（不需要云凭证，不调用任何 API）。

用法：
    cd envs/dev
    terraform plan -no-color -input=false -out=plan.bin
    terraform show -json plan.bin > ../../evidence/plan-dev.json
    python ../../scripts/plan_assert.py ../../evidence/plan-dev.json

断言内容：
  1. 模块配置里有且仅有 2 个应用子网、2 个数据子网、2 条 SNAT 条目、1 个 NAT 网关、1 个 EIP 及其关联；
  2. SNAT 条目的 source_vswitch_id 只引用 alicloud_vswitch.app，绝不引用 alicloud_vswitch.data；
  3. 唯一的 EIP 关联指向 NAT 网关（instance_type = Nat），没有任何 EIP 关联指向交换机；
  4. NAT 网关挂在应用子网 app[0] 上；
  5. 四个交换机的网段与预期一致（应用 10.20.0.0/20、10.20.16.0/20；数据 10.20.128.0/20、10.20.144.0/20）。
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

EXPECTED_RESOURCES = {
    "alicloud_vpc.this",
    "alicloud_vswitch.app",
    "alicloud_vswitch.data",
    "alicloud_nat_gateway.this",
    "alicloud_eip_address.nat",
    "alicloud_eip_association.nat",
    "alicloud_snat_entry.app",
}

APP_CIDRS = ["10.20.0.0/20", "10.20.16.0/20"]
DATA_CIDRS = ["10.20.128.0/20", "10.20.144.0/20"]

failures: list[str] = []
checks: list[str] = []


def check(name: str, ok: bool, detail: str = "") -> None:
    if ok:
        checks.append(f"PASS  {name}" + (f"  [{detail}]" if detail else ""))
    else:
        failures.append(f"FAIL  {name}" + (f"  [{detail}]" if detail else ""))


def refs(expr: dict | None) -> list[str]:
    if not expr:
        return []
    return list(expr.get("references", []))


def load(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("usage: python scripts/plan_assert.py <plan.json>")
        return 2

    doc = load(Path(argv[1]))
    module = doc["configuration"]["root_module"]["module_calls"]["network"]["module"]
    resources = {r["address"]: r for r in module["resources"]}
    expressions = {addr: r.get("expressions", {}) for addr, r in resources.items()}

    check("模块资源清单与预期一致", set(resources) == EXPECTED_RESOURCES,
          ", ".join(sorted(resources)))

    snat_refs = refs(expressions["alicloud_snat_entry.app"].get("source_vswitch_id"))
    check("SNAT source_vswitch_id 只引用应用子网",
          any(r == "alicloud_vswitch.app" for r in snat_refs)
          and not any("alicloud_vswitch.data" in r for r in snat_refs),
          "; ".join(snat_refs))

    eip_assoc = expressions["alicloud_eip_association.nat"]
    instance_type = (eip_assoc.get("instance_type") or {}).get("constant_value")
    instance_refs = refs(eip_assoc.get("instance_id"))
    check("唯一 EIP 关联到 NAT 网关（instance_type = Nat）",
          instance_type == "Nat" and any("alicloud_nat_gateway.this" in r for r in instance_refs),
          f"instance_type={instance_type}, instance_id refs={'; '.join(instance_refs)}")

    nat_refs = refs(expressions["alicloud_nat_gateway.this"].get("vswitch_id"))
    check("NAT 网关挂在应用子网 app[0] 上",
          any(r.startswith("alicloud_vswitch.app[0]") for r in nat_refs),
          "; ".join(nat_refs))

    no_eip_on_vswitch = all(
        "alicloud_vswitch" not in r
        for addr, exprs in expressions.items()
        if addr.startswith("alicloud_eip")
        for expr in exprs.values()
        for r in refs(expr)
    )
    check("没有任何 EIP 直接关联到交换机（数据子网无公网 IP）", no_eip_on_vswitch)

    changes = {rc["address"]: rc for rc in doc["resource_changes"]}
    vsw = {addr: changes[addr]["change"]["after"]
           for addr in changes if rc_type(changes[addr]) == "alicloud_vswitch"}
    check("plan 中 4 个交换机（2 应用 + 2 数据）",
          len([a for a in vsw if ".app[" in a]) == 2 and len([a for a in vsw if ".data[" in a]) == 2,
          ", ".join(sorted(vsw)))

    app_after = [vsw[a] for a in sorted(vsw) if ".app[" in a]
    data_after = [vsw[a] for a in sorted(vsw) if ".data[" in a]
    check("应用子网网段正确", [c["cidr_block"] for c in app_after] == APP_CIDRS,
          str([c["cidr_block"] for c in app_after]))
    check("数据子网网段正确", [c["cidr_block"] for c in data_after] == DATA_CIDRS,
          str([c["cidr_block"] for c in data_after]))

    snat_count = len([a for a in changes if rc_type(changes[a]) == "alicloud_snat_entry"])
    check("SNAT 条目数 = 应用子网数 = 2", snat_count == 2, str(snat_count))

    eip_count = len([a for a in changes if rc_type(changes[a]) == "alicloud_eip_address"])
    check("EIP 数量 = 1（唯一公网出口）", eip_count == 1, str(eip_count))

    for line in checks:
        print(line)
    for line in failures:
        print(line)

    print(f"SUMMARY: {len(checks)} passed, {len(failures)} failed")
    return 0 if not failures else 1


def rc_type(rc: dict) -> str:
    return rc.get("type", "")


if __name__ == "__main__":
    sys.exit(main(sys.argv))
