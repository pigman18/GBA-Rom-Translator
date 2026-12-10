#!/usr/bin/env python3
"""只读取证：判定 configs/<game>/tiles 里每个 tileset 的真实绘制路径与 sprite 尺寸。

## 回答的问题

`tiles_patcher export` 对某些地址按 8x8 拆成 N 张图（如 0x083B9C3C 拆 192 张），
但它们实际是 OAM 精灵按 32x16 拼出来的。本脚本用「解压 → 在 VRAM 定位 → 找引用
它的 OAM/BG map」判定：

  · 被 OAM 引用        ⇒ sprite，尺寸由 OAM 的 shape/size + tile 步进推出
  · 被 BG map 引用     ⇒ BG cells，尺寸由 tilemap 格子布局推出
  · 都未引用           ⇒ 未出现在该帧，换帧再试

## 用法

    python scripts/tilemap/classify_tilesets.py \
        --run work/POKEMON_RUBY_AXVJ00/bot/nav_full/20261209T154001_455750/origin \
        --frame 148

    # 只查某个地址
    python scripts/tilemap/classify_tilesets.py --run <dir> --frame 148 --addr 0x083B9C3C
"""
from __future__ import annotations

import argparse
import glob
import json
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src"))

from util.tiles_patcher import gba_address_to_offset, lz77_decompress  # noqa: E402

# GBA OAM shape/size → 像素尺寸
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
        shape = (a0 >> 14) & 3      # ATTR0 bit14-15
        size = (a1 >> 14) & 3       # ATTR1 bit14-15
        out.append({
            "slot": k, "x": x, "y": y, "tile": a2 & 0x3FF,
            "pal": (a2 >> 12) & 0xF, "prio": (a2 >> 10) & 3,
            "shape": shape, "size": size,
            "dims": OAM_DIMS.get((shape, size)),
        })
    return out


def bg_refs(vram: bytes, io: bytes):
    """返回 {全局tile号: [(bg, col, row, entry)]}"""
    refs = {}
    for i in range(4):
        cnt = struct.unpack_from("<H", io, 0x08 + i * 2)[0]
        if not (cnt & 0x3):
            continue
        charbase = ((cnt >> 2) & 0xF) * 0x4000
        mapbase = ((cnt >> 8) & 0x1F) * 0x800
        for k in range(1024):
            e = struct.unpack_from("<H", vram, mapbase + k * 2)[0]
            g = charbase // 32 + (e & 0x3FF)
            refs.setdefault(g, []).append((i, k % 32, k // 32, e))
    return refs


def analyze(rom: bytes, vram: bytes, io: bytes, oam: bytes, meta: dict):
    addr = int(meta["rom_address"], 16)
    bpp = 8 if meta["format"] == "8bpp" else 4
    ts = 64 if bpp == 8 else 32
    off = gba_address_to_offset(addr)
    comp = meta.get("compression")
    if comp in ("lz77", "lz77_swap"):
        raw = lz77_decompress(rom[off:], swap=(comp == "lz77_swap"))
    else:
        raw = rom[off:off + meta.get("raw_size", 0)]
    n_tiles = len(raw) // ts

    # 1) 在 VRAM 定位（BG 区 / OBJ 区）
    #    优先完整 raw 匹配；否则退回最长前缀（至少 8 tile），并记录匹配 tile 数，
    #    避免「前几 tile 恰好等于别处」的误命中。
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
            return {"status": "not_in_vram", "tiles": n_tiles}
        pos, matched = best_pos, best_n
    zone = "OBJ" if pos >= 0x10000 else "BG"
    base_tile = (pos - (0x10000 if zone == "OBJ" else 0)) // ts
    t_lo, t_hi = base_tile, base_tile + n_tiles

    # 2) OAM 引用
    sprites = [s for s in parse_oam(oam) if t_lo <= s["tile"] < t_hi]
    # 3) BG map 引用（BG 区才可能）
    brefs = {}
    if zone == "BG":
        all_refs = bg_refs(vram, io)
        brefs = {g: v for g, v in all_refs.items() if t_lo <= g < t_hi}

    result = {
        "tiles": n_tiles, "matched_tiles": matched, "zone": zone, "vram_off": pos,
        "base_tile": base_tile, "oam_hits": len(sprites), "bg_hits": len(brefs),
    }
    if sprites:
        # tile 步进 → 每 sprite 占几个 tile → 推 sprite 尺寸
        tiles = sorted({s["tile"] for s in sprites})
        steps = [b - a for a, b in zip(tiles, tiles[1:]) if b - a > 0]
        step = min(steps) if steps else None
        dims = sorted({s["dims"] for s in sprites if s["dims"]})
        pals = sorted({s["pal"] for s in sprites})
        result.update({
            "oam_step_tiles": step,
            "oam_dims_reported": dims,
            "oam_pal_banks": pals,
            "oam_tile_span": (tiles[0], tiles[-1]) if tiles else None,
        })
        # OAM 报的尺寸里取面积最大者作为真实 sprite 尺寸（同尺寸重复项如 8x16/8x32
        # 常是同一 sprite 的不同帧或不同段，按 tile 步进校验）
        if step:
            result["tiles_per_sprite"] = step
            result["sprite_px"] = (step * 8, dims[-1] if dims else None)
    return result


def main(argv=None) -> int:
    for s in (sys.stdout, sys.stderr):
        try:
            s.reconfigure(encoding="utf-8", errors="replace")
        except Exception:
            pass

    ap = argparse.ArgumentParser(description="只读判定 tileset 绘制路径与 sprite 尺寸")
    ap.add_argument("--run", required=True, help="含 NNN.vram.bin/pal.bin/io.bin/oam.bin 的目录")
    ap.add_argument("--frame", default="148")
    ap.add_argument("--rom", default=str(ROOT / "roms/origin/POKEMON_RUBY_AXVJ00.gba"))
    ap.add_argument("--meta-dir", default=str(ROOT / "configs/POKEMON_RUBY_AXVJ00/tiles/meta"))
    ap.add_argument("--addr", default=None, help="只查该地址")
    args = ap.parse_args(argv)

    run = Path(args.run)
    vram = (run / f"{args.frame}.vram.bin").read_bytes()
    io = (run / f"{args.frame}.io.bin").read_bytes()
    oam = (run / f"{args.frame}.oam.bin").read_bytes()
    rom = Path(args.rom).read_bytes()

    metas = []
    for p in sorted(glob.glob(str(Path(args.meta_dir) / "*_meta.json"))):
        m = json.loads(Path(p).read_text(encoding="utf-8"))
        if args.addr and m["rom_address"].upper() != args.addr.upper():
            continue
        metas.append(m)

    print(f"run={run} frame={args.frame}")
    for m in metas:
        r = analyze(rom, vram, io, oam, m)
        name = m["rom_address"]
        print(f"\n=== {name}  (meta: {m['format']} {m.get('sprite_size_px')} "
              f"count={m.get('sprite_count')} tps={m.get('tiles_per_sprite')})")
        print(f"    {r}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
