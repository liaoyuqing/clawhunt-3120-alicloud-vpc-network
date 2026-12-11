"""校验 README 的变量表与输出表是否覆盖 modules/network 里的全部变量与输出（AC4）。

用法（在仓库根目录）：
    python scripts/readme_check.py

检查项：
  1. README 中存在「变量」说明表，且每个变量名都出现在表格行首；
  2. README 中存在「输出」说明表，且每个输出名都出现在表格行首。
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MODULE = ROOT / "modules" / "network"
README = ROOT / "README.md"


def declared_names(path: Path, keyword: str) -> list[str]:
    text = path.read_text(encoding="utf-8")
    return re.findall(rf'^{keyword}\s+"([a-zA-Z0-9_]+)"', text, flags=re.MULTILINE)


def table_has(rows: str, name: str) -> bool:
    return re.search(rf"^\|\s*`?{re.escape(name)}`?\s*\|", rows, flags=re.MULTILINE) is not None


def main() -> int:
    variables = declared_names(MODULE / "variables.tf", "variable")
    outputs = declared_names(MODULE / "outputs.tf", "output")

    if not README.exists():
        print("FAIL  README.md 不存在")
        return 1

    readme = README.read_text(encoding="utf-8")
    failures: list[str] = []

    for name in variables:
        if not table_has(readme, name):
            failures.append(f"FAIL  变量表中缺少变量: {name}")
    for name in outputs:
        if not table_has(readme, name):
            failures.append(f"FAIL  输出表中缺少输出: {name}")

    print(f"INFO  模块变量 {len(variables)} 个: {', '.join(variables)}")
    print(f"INFO  模块输出 {len(outputs)} 个: {', '.join(outputs)}")
    for line in failures:
        print(line)
    if failures:
        print(f"SUMMARY: {len(failures)} failed")
        return 1
    print("SUMMARY: README 变量表与输出表覆盖全部变量和输出")
    return 0


if __name__ == "__main__":
    sys.exit(main())
