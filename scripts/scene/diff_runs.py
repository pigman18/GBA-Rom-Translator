#!/usr/bin/env python3
"""逐帧对比两个 bot run 的 translated PNG，输出差异帧清单与 bbox。

只读：不写 ROM、不改 run 目录（可选 --crops 才落裁剪图）。

用法：
    python scripts/scene/diff_runs.py <runA> <runB>
    python scripts/scene/diff_runs.py <runA> <runB> --exclude 0,0,40,160 --exclude 96,0,128,160
    python scripts/scene/diff_runs.py <runA> <runB> --crops work/_diff

参数：
    runA / runB   含 translated/ 的 run 目录（如 work/<game>/bot/<scene>/<stamp>）
    --exclude     x0,y0,x1,y1 排除区（可多次；用于剔除精灵/箭头动画相位噪声）
    --crops DIR   把有差异的帧按 bbox 裁图落 DIR
    --limit N     最多打印 N 个差异帧（默认 30）

判据：
    - 差异帧数 = 0 → 完全一致
    - 排除动画区后差异帧数 = 0 → 文字/UI 一致，剩余差异是相位噪声
    - 否则列出帧号、像素数、bbox，供逐帧人工核对
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image


def parse_box(s: str):
    x0, y0, x1, y1 = (int(v) for v in s.split(","))
    return (x0, y0, x1, y1)


def in_any(boxes, x, y) -> bool:
    for (x0, y0, x1, y1) in boxes:
        if x0 <= x < x1 and y0 <= y < y1:
            return True
    return False


def diff_frame(a_path: Path, b_path: Path, excludes):
    a = Image.open(a_path).convert("RGB")
    b = Image.open(b_path).convert("RGB")
    if a.size != b.size:
        return -1, None
    pa, pb = a.load(), b.load()
    w, h = a.size
    n = 0
    x0, y0, x1, y1 = w, h, -1, -1
    for y in range(h):
        for x in range(w):
            if pa[x, y] == pb[x, y]:
                continue
            if excludes and in_any(excludes, x, y):
                continue
            n += 1
            if x < x0:
                x0 = x
            if y < y0:
                y0 = y
            if x > x1:
                x1 = x
            if y > y1:
                y1 = y
    return n, (x0, y0, x1, y1) if n else None


def main(argv=None) -> int:
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace")
        except Exception:
            pass

    ap = argparse.ArgumentParser(description="逐帧对比两个 bot run 的 translated PNG")
    ap.add_argument("run_a", help="run A 目录（含 translated/）")
    ap.add_argument("run_b", help="run B 目录（含 translated/）")
    ap.add_argument("--exclude", action="append", default=[], metavar="x0,y0,x1,y1",
                    help="排除区，可多次")
    ap.add_argument("--crops", default=None, help="差异帧裁剪图输出目录")
    ap.add_argument("--limit", type=int, default=30, help="最多打印的差异帧数")
    args = ap.parse_args(argv)

    a_dir = Path(args.run_a) / "translated"
    b_dir = Path(args.run_b) / "translated"
    if not a_dir.is_dir() or not b_dir.is_dir():
        print(f"缺少 translated/：{a_dir} 或 {b_dir}", file=sys.stderr)
        return 2

    excludes = [parse_box(s) for s in args.exclude]
    fa = sorted(f for f in a_dir.iterdir() if f.suffix == ".png")
    fb = sorted(f for f in b_dir.iterdir() if f.suffix == ".png")
    n = min(len(fa), len(fb))

    diffs = []
    for i in range(n):
        cnt, bb = diff_frame(fa[i], fb[i], excludes)
        if cnt != 0:
            diffs.append((fa[i].name, cnt, bb))

    print(f"A={args.run_a}")
    print(f"B={args.run_b}")
    print(f"帧数 {len(fa)}/{len(fb)}，配对 {n}，差异帧 {len(diffs)}")
    if excludes:
        print(f"已排除区：{args.exclude}")
    for name, cnt, bb in diffs[: args.limit]:
        print(f"  {name}: {cnt}px bbox={bb}")
    if len(diffs) > args.limit:
        print(f"  ... 另有 {len(diffs) - args.limit} 帧")

    if args.crops and diffs:
        out = Path(args.crops)
        out.mkdir(parents=True, exist_ok=True)
        for name, cnt, bb in diffs:
            if not bb:
                continue
            x0, y0, x1, y1 = bb
            pad = 8
            ia = Image.open(a_dir / name).convert("RGB")
            ib = Image.open(b_dir / name).convert("RGB")
            box = (max(0, x0 - pad), max(0, y0 - pad),
                   min(ia.size[0], x1 + 1 + pad), min(ia.size[1], y1 + 1 + pad))
            stem = Path(name).stem
            ia.crop(box).save(out / f"{stem}_A.png")
            ib.crop(box).save(out / f"{stem}_B.png")
        print(f"裁剪图已落 {out}")

    return 0 if not diffs else 1


if __name__ == "__main__":
    sys.exit(main())
