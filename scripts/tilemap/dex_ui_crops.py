#!/usr/bin/env python3
"""图鉴 UI 逐帧裁图（标题胶囊 / 四页签 / 右下地图提示），只读。

三个观察区互不重叠：
  标题胶囊  (0, 8, 136, 24)     仅列表页（BG1 row1）
  四页签    (0, 0, 240, 16)     仅条目页/地图页（BG1 row0/1）
  地图提示  (144,124, 240,156)  仅地图页（OAM sprite）

用法：
  python scripts/tilemap/dex_ui_crops.py <run_dir> --side translated --area title
  python scripts/tilemap/dex_ui_crops.py <run_dir> --side origin --area tabs --frames 157,158,171
"""
from __future__ import annotations

import argparse
from pathlib import Path

from PIL import Image, ImageDraw

AREAS = {
    "title": (0, 8, 136, 24),
    "tabs": (0, 0, 240, 16),
    "hint": (144, 124, 240, 156),
}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("run", type=Path)
    ap.add_argument("--side", choices=("translated", "origin"), default="translated")
    ap.add_argument("--area", choices=sorted(AREAS), default="tabs")
    ap.add_argument("--frames", default=None, help="逗号分隔帧号；默认全部 png")
    ap.add_argument("--scale", type=int, default=3)
    ap.add_argument("--out", type=Path, default=None)
    a = ap.parse_args()

    side_dir = a.run / a.side if (a.run / a.side).is_dir() else a.run
    if a.frames:
        frames = [f.strip().replace(".png", "") for f in a.frames.split(",")]
    else:
        frames = sorted(p.stem for p in side_dir.glob("*.png"))

    box = AREAS[a.area]
    cw, ch = (box[2] - box[0]) * a.scale, (box[3] - box[1]) * a.scale
    row_h = ch + 16
    sheet = Image.new("RGB", (cw + 44, row_h * max(1, len(frames))), (20, 20, 20))
    draw = ImageDraw.Draw(sheet)

    y = 0
    for frame in frames:
        png = side_dir / f"{frame}.png"
        if not png.is_file():
            continue
        im = Image.open(png).convert("RGB")
        draw.text((2, y + 2), frame, fill=(255, 255, 0))
        sheet.paste(im.crop(box).resize((cw, ch), Image.NEAREST), (44, y + 14))
        y += row_h
        draw.line((0, y - 1, sheet.width, y - 1), fill=(70, 70, 70))

    out = a.out or (a.run / f"_dex_{a.area}_{a.side}.png")
    sheet.save(out)
    print(f"[out] {out}  ({sheet.width}x{sheet.height}, {len(frames)} frames)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
