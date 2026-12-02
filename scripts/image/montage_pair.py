#!/usr/bin/env python3
"""把若干张截图裁同一区域后竖直拼成对照图（带标题），用于 BUG 修复取证。

用法：
    python scripts/image/montage_pair.py out.png \
        --row "修复前|old.png,修复后|new.png" [--row ...] \
        --crop 0,120,240,164 --scale 3
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

FONT_CANDIDATES = [
    r"C:\Windows\Fonts\msyh.ttc",
    r"C:\Windows\Fonts\simhei.ttf",
    r"C:\Windows\Fonts\simsun.ttc",
]


def _font(size: int = 14):
    for path in FONT_CANDIDATES:
        if Path(path).is_file():
            try:
                return ImageFont.truetype(path, size)
            except Exception:
                continue
    return ImageFont.load_default()

for _s in (sys.stdout, sys.stderr):
    try:
        _s.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--row", action="append", required=True, help='行标签与图片："标签|a.png,标签|b.png"')
    ap.add_argument("--crop", default=None, help="x0,y0,x1,y1")
    ap.add_argument("--scale", type=int, default=3)
    ap.add_argument("--gap", type=int, default=6)
    args = ap.parse_args()

    rows = []
    for spec in args.row:
        items = []
        for part in spec.split(","):
            label, _, path = part.partition("|")
            im = Image.open(path).convert("RGB")
            if args.crop:
                box = tuple(int(v) for v in args.crop.split(","))
                im = im.crop(box)
            if args.scale != 1:
                im = im.resize((im.width * args.scale, im.height * args.scale), Image.NEAREST)
            items.append((label.strip(), im))
        rows.append(items)

    font = _font(14)
    label_h = 20
    width = max(sum(im.width + 8 for _, im in r) + 8 for r in rows if r)
    height = sum(max(im.height for _, im in r) + label_h + args.gap for r in rows if r) + args.gap
    canvas = Image.new("RGB", (width, height), (24, 24, 24))
    d = ImageDraw.Draw(canvas)
    y = args.gap
    for r in rows:
        if not r:
            continue
        x = 8
        row_h = max(im.height for _, im in r)
        for label, im in r:
            d.text((x, y), label, fill=(255, 230, 120), font=font)
            canvas.paste(im, (x, y + label_h))
            x += im.width + 8
        y += row_h + label_h + args.gap

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out)
    print(f"{out} {canvas.width}x{canvas.height}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

