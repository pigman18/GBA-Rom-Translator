#!/usr/bin/env python3
"""图鉴 UI 逐帧可疑色扫描（只读）。

思路：同一 UI 区域在不同帧里的颜色集合是稳定的（调色板固定）。先把某
区域的「合法颜色」白名单跑出来（取多数帧的并集或指定参考帧），再逐帧
检查区域里是否出现白名单外的颜色；出现即标记该帧，供人工看图复核。

用法：
  python scripts/tilemap/dex_ui_scan.py <run_dir> --area title --ref 016,017 --frames 003-148
  python scripts/tilemap/dex_ui_scan.py <run_dir> --area tabs  --ref 158,171 --frames 149-171
  python scripts/tilemap/dex_ui_scan.py <run_dir> --area hint  --ref 130
"""
from __future__ import annotations

import argparse
from collections import Counter
from pathlib import Path

from PIL import Image

AREAS = {
    "title": (0, 8, 136, 24),
    "tabs": (0, 0, 240, 16),
    "hint": (144, 124, 240, 156),
    "full": (0, 0, 240, 160),
}


def parse_frames(s: str | None) -> list[int] | None:
    if not s:
        return None
    out: list[int] = []
    for part in s.split(","):
        part = part.strip()
        if "-" in part:
            a, b = part.split("-")
            out.extend(range(int(a), int(b) + 1))
        elif part:
            out.append(int(part))
    return out


def colors_of(png: Path, box: tuple[int, int, int, int]) -> Counter:
    im = Image.open(png).convert("RGB").crop(box)
    data = im.get_flattened_data() if hasattr(im, "get_flattened_data") else list(im.getdata())
    return Counter(data)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("run", type=Path)
    ap.add_argument("--side", choices=("translated", "origin"), default="translated")
    ap.add_argument("--area", choices=sorted(AREAS), default="tabs")
    ap.add_argument("--ref", default=None, help="参考帧（逗号/区间），其颜色作为白名单；默认全部帧并集")
    ap.add_argument("--frames", default=None, help="待检帧（逗号/区间），默认全部")
    ap.add_argument("--min-px", type=int, default=3, help="白名单外像素超过该值才标记")
    a = ap.parse_args()

    side_dir = a.run / a.side if (a.run / a.side).is_dir() else a.run
    box = AREAS[a.area]
    all_frames = sorted(int(p.stem) for p in side_dir.glob("*.png") if p.stem.isdigit())
    check = parse_frames(a.frames) or all_frames
    refs = parse_frames(a.ref)

    allowed: set[tuple[int, int, int]] = set()
    if refs:
        for f in refs:
            p = side_dir / f"{f:03d}.png"
            if p.is_file():
                allowed.update(colors_of(p, box))
    else:
        for f in all_frames:
            allowed.update(colors_of(side_dir / f"{f:03d}.png", box))

    print(f"area={a.area} box={box} allowed_colors={len(allowed)}")
    bad = 0
    for f in check:
        p = side_dir / f"{f:03d}.png"
        if not p.is_file():
            print(f"{f:03d} MISSING")
            bad += 1
            continue
        c = colors_of(p, box)
        unknown = {col: n for col, n in c.items() if col not in allowed}
        n = sum(unknown.values())
        if n > a.min_px:
            bad += 1
            top = sorted(unknown.items(), key=lambda kv: -kv[1])[:4]
            print(f"{f:03d} SUSPECT unknown_px={n} {top}")
    print(f"checked={len(check)} suspect={bad}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
