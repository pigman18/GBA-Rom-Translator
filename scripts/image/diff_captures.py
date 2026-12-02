#!/usr/bin/env python3
"""A/B 对比两次采集（同场景、同脚本，仅 ROM 差一个 hook），逐帧算像素差。

用途：BUG-21 修复的回归证据——列出「修复版与基线版画面不同」的所有帧，
      给出差异像素数与包围盒，判断差异是否只落在预期区域（消息框）。

用法：
    python scripts/image/diff_captures.py <base_dir> <new_dir> [--min 30]
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

from PIL import Image

for _s in (sys.stdout, sys.stderr):
    try:
        _s.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass


def diff(a: Path, b: Path):
    ia = Image.open(a).convert("RGB")
    ib = Image.open(b).convert("RGB")
    if ia.size != ib.size:
        return None
    pa, pb = ia.load(), ib.load()
    w, h = ia.size
    n = 0
    x0 = y0 = 10**9
    x1 = y1 = -1
    for y in range(h):
        for x in range(w):
            if pa[x, y] != pb[x, y]:
                n += 1
                if x < x0:
                    x0 = x
                if y < y0:
                    y0 = y
                if x > x1:
                    x1 = x
                if y > y1:
                    y1 = y
    if n == 0:
        return (0, None)
    return (n, (x0, y0, x1, y1))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("base")
    ap.add_argument("new")
    ap.add_argument("--min", type=int, default=20, help="差异像素小于此值视为噪声不报")
    ap.add_argument("--json-out", default=None)
    args = ap.parse_args()

    bd, nd = Path(args.base), Path(args.new)
    dt, do = nd / "translated", bd / "translated"
    if not dt.is_dir() or not do.is_dir():
        print(f"缺少 translated/: {dt} / {do}")
        return 2

    frames = sorted(dt.glob("*.png"), key=lambda p: int(re.sub(r"\D", "", p.stem) or 0))
    rows = []
    for f in frames:
        g = do / f.name
        if not g.exists():
            continue
        r = diff(g, f)
        if not r:
            continue
        n, box = r
        if n >= args.min:
            rows.append({"frame": f.stem, "px": n, "box": box})

    print(f"[diff] {nd.name} vs {bd.name}: {len(frames)} 帧, 超阈值 {len(rows)} 帧")
    for r in rows[:60]:
        print(f"   {r['frame']:>4}  px={r['px']:>5}  box={r['box']}")
    if len(rows) > 60:
        print(f"   ... 另有 {len(rows)-60} 帧")
    if args.json_out:
        Path(args.json_out).write_text(json.dumps(rows, ensure_ascii=False, indent=2), encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
