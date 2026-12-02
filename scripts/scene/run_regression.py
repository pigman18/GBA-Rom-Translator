#!/usr/bin/env python3
"""BUG-21 修复后的多场景回归：批量跑 bot 场景并汇总取证目录。

只负责「跑 + 记目录」，审图仍按 bot/SKILL.md 人工对比 origin vs translated。
用法：
    python scripts/scene/run_regression.py [场景名 ...]
    默认跑内置高风险清单。
"""
from __future__ import annotations

import json
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PY = r"C:\Python314\python.exe"
GAME = "POKEMON_RUBY_AXVJ00"
SAVE = r"bot\scenes\POKEMON_RUBY_AXVJ00\saves\pc_warp.sav"

DEFAULT_SCENES = [
    "start_menu",
    "save",
    "pokemon_menu",
    "bag",
    "bag_pockets",
    "pc_storage",
    "battle_dialog",
    "dex",
    "shop",
    "page_sweep",
    "ui_sweep",
    "options_sweep",
]


def run_scene(scene: str) -> dict:
    t0 = time.time()
    cmd = [PY, r"bot\run.py", GAME, scene, "--save", SAVE]
    p = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, encoding="utf-8", errors="replace")
    tail = (p.stdout or "").strip().splitlines()
    cap = None
    pairs = None
    for line in tail:
        if "frame-aligned pairs:" in line:
            rest = line.split("frame-aligned pairs:", 1)[1].strip()
            cap = rest.split("\\manifest.json")[0]
            try:
                pairs = int(rest.split("[[")[0].split()[-1]) if False else None
            except Exception:
                pairs = None
    # fallback: find newest dir for this scene
    if cap is None:
        base = ROOT / "work" / GAME / "bot" / scene
        if base.is_dir():
            dirs = sorted([d for d in base.iterdir() if d.is_dir()])
            if dirs:
                cap = str(dirs[-1])
    return {
        "scene": scene,
        "returncode": p.returncode,
        "capture": cap,
        "seconds": round(time.time() - t0, 1),
        "race": ("[bot] translated 读档证明通过" in (p.stdout or "")),
    }


def main() -> int:
    scenes = sys.argv[1:] or DEFAULT_SCENES
    out = []
    for sc in scenes:
        print(f"[reg] {sc} ...", flush=True)
        r = run_scene(sc)
        print(f"[reg] {sc} rc={r['returncode']} {r['seconds']}s -> {r['capture']}", flush=True)
        out.append(r)
    p = ROOT / "work" / "_bug21_review" / "regression_run.json"
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(out, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"[reg] summary -> {p}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
