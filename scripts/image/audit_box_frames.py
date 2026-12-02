#!/usr/bin/env python3
"""自动初筛采集帧：找出「消息框文字疑似被抹掉 / 出现大块空白」的帧。

原理：同一帧 origin 与 translated 的底部消息框文字带各数一次深色像素。
汉化字形更密，正常应 >= origin；若 translated 反而明显更少（<55%），
说明正文被清掉/没画出来 → 标红待人工复核。

用法：
    python scripts/image/audit_box_frames.py <capture_dir> [--band y0,y1] [--thr 0.55]
    <capture_dir> 下需有 origin/ 与 translated/ 两个子目录（帧名同名）。
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

from PIL import Image

for _s in (sys.stdout, sys.stderr):
    try:
        _s.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass

X0, X1 = 12, 228


def dark_count(im: Image.Image, y0: int, y1: int) -> int:
    px = im.load()
    n = 0
    for y in range(y0, y1):
        for x in range(X0, X1):
            r, g, b = px[x, y][:3]
            if r + g + b < 360:
                n += 1
    return n


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("capture")
    ap.add_argument("--band", default="122,154")
    ap.add_argument("--thr", type=float, default=0.55)
    args = ap.parse_args()

    cap = Path(args.capture)
    o_dir, t_dir = cap / "origin", cap / "translated"
    if not o_dir.is_dir() or not t_dir.is_dir():
        print(f"缺少 origin/ 或 translated/: {cap}")
        return 2
    y0, y1 = (int(v) for v in args.band.split(","))

    frames = sorted(t_dir.glob("*.png"), key=lambda p: int(re.sub(r"\D", "", p.stem) or 0))
    flagged = []
    for t in frames:
        o = o_dir / t.name
        if not o.exists():
            continue
        toc = dark_count(Image.open(t).convert("RGB"), y0, y1)
        ooc = dark_count(Image.open(o).convert("RGB"), y0, y1)
        if ooc >= 40 and toc < ooc * args.thr:
            flagged.append((t.stem, ooc, toc, round(toc / ooc, 3) if ooc else 0))

    rel = cap.name
    if not flagged:
        print(f"[ok] {rel}: {len(frames)} 帧，无『文字被抹』嫌疑")
    else:
        print(f"[!!] {rel}: {len(flagged)}/{len(frames)} 帧可疑")
        for name, ooc, toc, ratio in flagged:
            print(f"     {name}: origin={ooc} translated={toc} ratio={ratio}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
