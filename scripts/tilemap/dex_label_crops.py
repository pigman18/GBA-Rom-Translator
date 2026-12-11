#!/usr/bin/env python3
"""图鉴列表四条 OBJ 标签的逐帧裁图工具（只读）。

四条标签在 JP/我们的产物里的屏幕区域（240×160）：
  发现数量    (0, 24, 64, 16)
  捕获数量    (0, 56, 64, 16)
  START 标签  (0,112, 64, 16)
  SELECT 标签 (0,136, 64, 16)

用法：
  python scripts/tilemap/dex_label_crops.py <run_dir> --side translated
  python scripts/tilemap/dex_label_crops.py <run_dir> --side origin --frames 016,025
  python scripts/tilemap/dex_label_crops.py <run_dir> --side translated --scale 3

输出：<run_dir>/_dex_label_crops_<side>.png（每帧一行，四块标签横排）
"""
from __future__ import annotations

import argparse
from pathlib import Path

from PIL import Image, ImageDraw

REGIONS = [
    ("发现", (0, 24, 64, 16)),
    ("捕获", (0, 56, 64, 16)),
    ("START", (0, 112, 64, 16)),
    ("SELECT", (0, 136, 64, 16)),
]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("run", type=Path, help="bot run 目录（含 origin/translated）")
    ap.add_argument("--side", choices=("translated", "origin"), default="translated")
    ap.add_argument("--frames", default=None, help="逗号分隔帧号；默认取 side 下全部 png")
    ap.add_argument("--scale", type=int, default=3)
    ap.add_argument("--out", type=Path, default=None)
    a = ap.parse_args()

    side_dir = a.run / a.side if (a.run / a.side).is_dir() else a.run
    if a.frames:
        frames = [f.strip().replace(".png", "") for f in a.frames.split(",")]
    else:
        frames = sorted(p.stem for p in side_dir.glob("*.png"))

    cell_w = max(r[2] for _, r in REGIONS) * a.scale
    cell_h = max(r[3] for _, r in REGIONS) * a.scale
    label_w = 64
    row_h = cell_h + 16
    sheet = Image.new("RGB", (label_w + cell_w * len(REGIONS), row_h * len(frames)),
                      (24, 24, 24))
    draw = ImageDraw.Draw(sheet)

    for ri, frame in enumerate(frames):
        png = side_dir / f"{frame}.png"
        if not png.is_file():
            continue
        im = Image.open(png).convert("RGB")
        y = ri * row_h
        draw.text((2, y + 2), frame, fill=(255, 255, 0))
        for ci, (name, box) in enumerate(REGIONS):
            x0, y0, w, h = box
            crop = im.crop((x0, y0, x0 + w, y0 + h)).resize(
                (w * a.scale, h * a.scale), Image.NEAREST)
            x = label_w + ci * cell_w
            sheet.paste(crop, (x, y + 16))
            draw.text((x + 2, y + 2), name, fill=(180, 220, 255))
        draw.line((0, y + row_h - 1, sheet.width, y + row_h - 1), fill=(70, 70, 70))

    out = a.out or (a.run / f"_dex_label_crops_{a.side}.png")
    sheet.save(out)
    print(f"[out] {out}  ({sheet.width}x{sheet.height}, {len(frames)} frames)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
