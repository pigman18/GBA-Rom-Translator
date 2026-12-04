#!/usr/bin/env python3
"""一次跑完 BG + OBJ 采集，并合并成一份 catalog.json。

用法：
  python scripts/scene_assets/harvest_scene_bundle.py \
      --scenes gamecorner_slots,contest_run --frames 24 -o work/scene_bundle

产物：
  <out>/bg/catalog.json      BG 层图块集（含 cells / palette / crop）
  <out>/obj/catalog.json     OBJ 精灵图块集
  <out>/catalog.json         两者合并、按 (场景, 帧, 地址, 裁剪, 格子) 去重
  <out>/report.md            各图块集覆盖摘要

下一步：
  python scripts/scene_assets/emit_scene_presets.py \
      --catalog <out>/catalog.json --out work/scene_presets.yaml --verify
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent


def run(cmd: list[str]) -> None:
    env = {**os.environ, "PYTHONIOENCODING": "utf-8",
           "OPENBLAS_NUM_THREADS": "1", "OMP_NUM_THREADS": "1"}
    print("[run]", " ".join(cmd))
    subprocess.run(cmd, cwd=str(ROOT), env=env, check=True)


def load(path: Path) -> list[dict]:
    if not path.is_file():
        return []
    return json.loads(path.read_text(encoding="utf-8"))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--scenes", default="all")
    ap.add_argument("--frames", type=int, default=16)
    ap.add_argument("--runs", type=int, default=1)
    ap.add_argument("--per-frame", action="store_true",
                    help="BG 图块集按帧各留一条（同一图块集 + 不同格子表的界面）")
    ap.add_argument("-o", "--out", default="work/scene_bundle")
    args = ap.parse_args()

    out = (ROOT / args.out).resolve()
    bg_dir = out / "bg"
    obj_dir = out / "obj"
    bg_dir.mkdir(parents=True, exist_ok=True)
    obj_dir.mkdir(parents=True, exist_ok=True)

    py = sys.executable
    bg_cmd = [py, str(HERE / "harvest_all_scene_assets.py"),
              "--scenes", args.scenes, "--frames", str(args.frames),
              "--runs", str(args.runs), "-o", str(bg_dir)]
    if args.per_frame:
        bg_cmd.append("--per-frame")
    run(bg_cmd)
    run([py, str(HERE / "harvest_obj_assets.py"),
         "--scenes", args.scenes, "--frames", str(args.frames),
         "-o", str(obj_dir)])

    merged: list[dict] = []
    seen = set()
    for p in (bg_dir / "catalog.json", obj_dir / "catalog.json"):
        for e in load(p):
            key = (e.get("scene"), e.get("frame"),
                   e.get("tileset", {}).get("address"),
                   e.get("tileset", {}).get("offset", 0),
                   tuple(e.get("crop") or ()),
                   len(e.get("cells") or []))
            if key in seen:
                continue
            seen.add(key)
            merged.append(e)

    (out / "catalog.json").write_text(
        json.dumps(merged, ensure_ascii=False, indent=1), encoding="utf-8")

    # 简短摘要：按图块集地址分组
    groups: dict[str, list[dict]] = {}
    for e in merged:
        addr = e["tileset"]["address"].lower()
        groups.setdefault(addr, []).append(e)
    lines = [f"# 场景图块集采集摘要", "",
             f"- 场景：`{args.scenes}`",
             f"- 条目：{len(merged)}",
             f"- 唯一图块集：{len(groups)}", ""]
    for addr, items in sorted(groups.items()):
        scenes = sorted({x["scene"] for x in items})
        best = max(items, key=lambda x: x.get("cell_count", 0))
        lines.append(f"## {addr} — {len(items)} 条 / 场景 {', '.join(scenes)}")
        lines.append(f"- 最大格子：{best.get('cell_count')}，裁剪：{best.get('crop')}")
        lines.append(f"- 参考图：`{best.get('png')}`")
        lines.append("")
    (out / "report.md").write_text("\n".join(lines), encoding="utf-8")

    print(f"合并 {len(merged)} 条 / {len(groups)} 个图块集 → {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
