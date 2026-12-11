"""把真实终端日志渲染成 PNG（用于在交付正文/README 中附「plan 阶段变量校验失败」的截图）。

用法（仓库根目录）：
    python scripts/render_log_png.py evidence/10-plan-overlap-fail.log evidence/10-plan-overlap-fail.png

只做渲染，不改动文本内容：从日志里截取从 "Error: Invalid value for variable" 起的错误段，
按等宽字体画成终端风格图片。
"""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

# 优先用带中文字形的字体，避免日志里的中文渲染成方块
FONT_CANDIDATES = [
    r"C:\Windows\Fonts\msyh.ttc",
    r"C:\Windows\Fonts\simhei.ttf",
    r"C:\Windows\Fonts\consola.ttf",
    "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc",
]

BG = (24, 26, 30)
FG = (222, 226, 230)
FG_ERR = (255, 138, 128)
FG_DIM = (150, 155, 165)
FONT_SIZE = 15
PAD = 18
LINE_H = 20


def load_font() -> ImageFont.FreeTypeFont:
    for path in FONT_CANDIDATES:
        if Path(path).exists():
            return ImageFont.truetype(path, FONT_SIZE)
    return ImageFont.load_default()


def tail_section(text: str) -> list[str]:
    lines = text.splitlines()
    start = None
    for i, line in enumerate(lines):
        if "Error: Invalid value for variable" in line:
            start = i
            break
    if start is None:
        start = max(0, len(lines) - 40)
    return lines[start:]


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print("usage: python scripts/render_log_png.py <log> <png>")
        return 2

    src, dst = Path(argv[1]), Path(argv[2])
    body = tail_section(src.read_text(encoding="utf-8", errors="replace"))

    font = load_font()
    width = max(int(font.getlength(line)) for line in body) + PAD * 2
    width = min(max(width, 920), 1600)
    height = PAD * 2 + LINE_H * len(body) + 34

    img = Image.new("RGB", (width, height), BG)
    draw = ImageDraw.Draw(img)
    draw.rectangle([0, 0, width, 30], fill=(38, 41, 47))
    draw.text((PAD, 8), "PowerShell  E:\\...\\examples\\overlap-check  |  terraform plan  ->  EXIT_CODE=1",
              font=font, fill=FG_DIM)

    y = 40
    for line in body:
        color = FG_ERR if line.startswith("Error:") else FG
        if line.startswith("EXIT_CODE="):
            color = FG_ERR
        draw.text((PAD, y), line, font=font, fill=color)
        y += LINE_H

    img.save(dst)
    print(f"PNG saved: {dst} ({img.width}x{img.height}, {len(body)} lines)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
