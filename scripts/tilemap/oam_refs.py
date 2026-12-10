#!/usr/bin/env python3
"""只读取证：列出某个 tileset 在某一帧被哪些 OAM 引用（位置/尺寸/tile 号）。

用于判断「导出粒度」：同一行相邻的若干 OAM 是否拼成一条完整标签。

用法::

    python scripts/tilemap/oam_refs.py \
        --run work/POKEMON_RUBY_AXVJ00/bot/nav_full/<ts>/origin \
        --frame 148 --addr 0x083B9C3C
"""
from __future__ import annotations

import argparse
import json
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src"))

from util.tiles_patcher import gba_address_to_offset, lz77_decompress  # noqa: E402

OAM_DIMS = {
    (0, 0): (8, 8), (0, 1): (16, 16), (0, 2): (32, 32), (0, 3): (64, 64),
    (1, 0): (16, 8), (1, 1): (32, 8), (1, 2): (32, 16), (1, 3): (64, 32),
    (2, 0): (8, 16), (2, 1): (8, 32), (2, 2): (16, 32), (2, 3): (32, 64),
}


def parse_oam(oam: bytes):
    out = []
    for k in range(128):
        a0, a1, a2 = struct.unpack_from("<HHH", oam, k * 8)
        if a0 == 0 and a1 == 0 and a2 == 0:
            continue
        y = a0 & 0xFF
        x = a1 & 0x1FF
        if y >= 160:
            y -= 256
        if x >= 240:
            x -= 512
        shape = (a0 >> 14) & 3
        size = (a1 >> 14) & 3
        out.append({
            "slot": k, "x": x, "y": y, "tile": a2 & 0x3FF,
            "pal": (a2 >> 12) & 0xF,
            "dims": OAM_DIMS.get((shape, size)),
            "affine": bool(a0 & 0x100),
        })
    return out


def load_raw(rom: bytes, meta: dict) -> bytes:
    off = gba_address_to_offset(int(meta["rom_address"], 16))
    comp = meta.get("compression")
    if comp in ("lz77", "lz77_swap"):
        return lz77_decompress(rom[off:], swap=(comp == "lz77_swap"))
    return rom[off:off + meta.get("raw_size", 0)]


def main(argv=None) -> int:
    for s in (sys.stdout, sys.stderr):
        try:
            s.reconfigure(encoding="utf-8", errors="replace")
        except Exception:
            pass
    ap = argparse.ArgumentParser(description="只读列出 tileset 的 OAM 引用")
    ap.add_argument("--run", required=True)
    ap.add_argument("--frame", required=True)
    ap.add_argument("--addr", required=True)
    ap.add_argument("--rom", default=str(ROOT / "roms/origin/POKEMON_RUBY_AXVJ00.gba"))
    ap.add_argument("--meta-dir", default=str(ROOT / "configs/POKEMON_RUBY_AXVJ00/tiles/meta"))
    args = ap.parse_args(argv)

    run = Path(args.run)
    vram = (run / f"{args.frame}.vram.bin").read_bytes()
    oam = (run / f"{args.frame}.oam.bin").read_bytes()
    rom = Path(args.rom).read_bytes()

    meta_path = Path(args.meta_dir) / f"{args.addr}_meta.json"
    meta = json.loads(meta_path.read_text(encoding="utf-8"))
    raw = load_raw(rom, meta)
    ts = 64 if meta["format"] == "8bpp" else 32
    n_tiles = len(raw) // ts

    pos = vram.find(raw)
    matched = n_tiles
    if pos < 0:
        best_pos, best_n = -1, 0
        for k in range(8, n_tiles + 1):
            p = vram.find(raw[:ts * k])
            if p < 0:
                break
            best_pos, best_n = p, k
        if best_pos < 0:
            print(f"{args.addr}: 不在该帧 VRAM")
            return 1
        pos, matched = best_pos, best_n
    zone = "OBJ" if pos >= 0x10000 else "BG"
    base = (pos - (0x10000 if zone == "OBJ" else 0)) // ts
    print(f"{args.addr}: zone={zone} base_tile={base} matched={matched}/{n_tiles} tiles")

    hits = [s for s in parse_oam(oam) if base <= s["tile"] < base + matched]
    hits.sort(key=lambda s: (s["y"], s["x"]))
    print(f"OAM 引用 {len(hits)} 个（按 y,x 排序）:")
    prev = None
    for s in hits:
        gap = ""
        if prev and prev["y"] == s["y"]:
            gap = f" dx={s['x'] - prev['x']}"
        print(f"  slot={s['slot']:3d} x={s['x']:4d} y={s['y']:3d} "
              f"tile={s['tile']:4d} dims={s['dims']} pal={s['pal']} "
              f"affine={s['affine']}{gap}")
        prev = s
    return 0


if __name__ == "__main__":
    sys.exit(main())
