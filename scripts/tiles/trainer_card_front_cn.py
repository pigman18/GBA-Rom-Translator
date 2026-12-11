# -*- coding: utf-8 -*-
"""训练家卡片正面固定标签汉化（JP 卡图 + CN 字形）。

已实测的链路（JP ROM，2026-12-12 反汇编 + 层图取证）：
  0x080905D8 literal = 0x0838852C  gMenuTrainerCard_Gfx（0x1480B，4bpp）
  0x08389D64/68      = 0x0838A0C0  front  map（30 列 × 20 行，0x3C/行）
                       0x0838AA20  front2 map（link card）
  0x08090664         TrainerCard_LoadCardTileMap：
                     按 30 列读源，写到 0x06004800 的 32 列 map（行补齐）
  0x080906A8 literal = 0x0838A570  back map（不在此脚本内）

CN 参考图：0x08E8B4E0（0x1480B）、front 0x08E8CAC0、front2 0x08E8D4C0，
均为 32 列布局；其 row5..13 的标签格子与 JP 30 列 map 的屏幕位置一一对应。

做法：
  1. label tile（8x16，上下两片）从 CN tileset 复制到 JP tileset 的同号槽。
     CN 的 0x59/0x69 是背景条纹（= JP 0x01），JP 0x59/0x69 被背面 map 的
     装饰条引用，不能覆盖；map 里对应格子直接写 0x01。
  2. front/front2 30 列 map 的 row5..13 用 CN 同 row 的 col0..29 覆盖，
     并把 0x59/0x69 改成 0x01。
  3. 生成 assets/*.bin 与 patches/trainer_card_front_cn.asm。

--preview 只做静态渲染（30→32 展开），不写任何 ROM。
"""
from __future__ import annotations

import argparse
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
JP = (ROOT / "roms" / "origin" / "POKEMON_RUBY_AXVJ00.gba").read_bytes()
CN = (ROOT / "roms" / "translated" / "宝可梦红宝石美版汉化.gba").read_bytes()

JP_TILESET = 0x0838852C
TILESET_SIZE = 0x1480
CN_TILESET = 0x08E8B4E0
JP_FRONT = 0x0838A0C0
JP_FRONT2 = 0x0838AA20
CN_FRONT = 0x08E8CAC0
CN_FRONT2 = 0x08E8D4C0
MAP_SIZE = 0x500
SRC_STRIDE = 0x3C          # JP 源 map 30 列
DST_STRIDE = 0x40          # 运行时 VRAM map 32 列
LABEL_ROWS = range(5, 14)  # row5..13，含 8x16 字形的上下两片
# CN 的 0x59/0x69 只是背景条纹（与 JP 的 0x01 逐字节相同）；JP 的 0x59/0x69
# 被背面 map 用作装饰条，不能覆盖，也不能挪用 0x9D（背面 BG1 在用）。
REMAP = {0x59: 0x01, 0x69: 0x01}

# 正面标签涉及的 tile（由 CN row5..13 实测）。
# 0x06..0x0B 是 row14 底部「リーダバッジ/徽章」；0x80..0x8A / 0x90..0x9A 是
# row2/3 顶部「トレーナーカード/训练家卡」。三组在 front/front2/back 中
# 只被各自那一行引用（实测），可原地替换。
LABEL_TILES = [
    0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B,
    0x20, 0x21, 0x22, 0x30, 0x31, 0x32,
    0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x50, 0x51, 0x52, 0x53, 0x54, 0x55,
    0x60, 0x61, 0x62, 0x63, 0x64, 0x65, 0x70, 0x71, 0x72, 0x73, 0x74, 0x75,
    0x46, 0x47, 0x48, 0x56, 0x57, 0x58, 0x66, 0x67, 0x68, 0x76, 0x77, 0x78,
] + list(range(0x80, 0x8B)) + list(range(0x90, 0x9B))
ASSET_TILES = ROOT / "configs/POKEMON_RUBY_AXVJ00/hook/assets/trainer_card_front_cn_tiles.bin"
ASSET_FRONT = ROOT / "configs/POKEMON_RUBY_AXVJ00/hook/assets/trainer_card_front_cn_map.bin"
ASSET_FRONT2 = ROOT / "configs/POKEMON_RUBY_AXVJ00/hook/assets/trainer_card_front2_cn_map.bin"
PATCH_ASM = ROOT / "configs/POKEMON_RUBY_AXVJ00/hook/patches/trainer_card_front_cn.asm"


def rd(rom: bytes, addr: int, size: int) -> bytes:
    off = addr - 0x08000000
    return rom[off:off + size]


def build() -> tuple[bytes, bytes, bytes]:
    cn_tiles = rd(CN, CN_TILESET, TILESET_SIZE)
    tiles = bytearray(rd(JP, JP_TILESET, TILESET_SIZE))
    for t in LABEL_TILES:
        dst = REMAP.get(t, t)
        tiles[dst * 32:(dst + 1) * 32] = cn_tiles[t * 32:(t + 1) * 32]

    cn_front = rd(CN, CN_FRONT, MAP_SIZE)
    cn_front2 = rd(CN, CN_FRONT2, MAP_SIZE)
    maps = []
    for jp_addr, cn_map in ((JP_FRONT, cn_front), (JP_FRONT2, cn_front2)):
        m = bytearray(rd(JP, jp_addr, MAP_SIZE))
        for row in LABEL_ROWS:
            for col in range(30):
                val = struct.unpack_from("<H", cn_map, row * DST_STRIDE + col * 2)[0]
                tile = val & 0x3FF
                if tile in REMAP:
                    val = (val & ~0x3FF) | REMAP[tile]
                struct.pack_into("<H", m, row * SRC_STRIDE + col * 2, val)
        maps.append(bytes(m))
    return bytes(tiles), maps[0], maps[1]


def preview(tiles: bytes, front: bytes, out: Path) -> None:
    from PIL import Image

    pal = (ROOT / "tools/pokeruby/graphics/trainer_card/trainer_card_0star.pal").read_text(
        errors="replace").splitlines()
    cols = []
    for line in pal:
        p = line.split()
        if len(p) == 3 and all(x.isdigit() for x in p):
            cols.append(tuple(int(x) for x in p))
    cols = cols[:16]
    expanded = bytearray(MAP_SIZE)
    for row in range(20):
        struct.pack_into("<30H", expanded, row * DST_STRIDE,
                         *struct.unpack_from("<30H", front, row * SRC_STRIDE))
    im = Image.new("RGB", (240, 160), (0, 0, 0))
    for row in range(20):
        for col in range(30):
            v = struct.unpack_from("<H", expanded, row * DST_STRIDE + col * 2)[0]
            t = v & 0x3FF
            ph, pv = (v >> 10) & 1, (v >> 11) & 1
            if t * 32 + 32 > len(tiles):
                continue
            for y in range(8):
                for x in range(8):
                    sx = 7 - x if ph else x
                    sy = 7 - y if pv else y
                    px = (tiles[t * 32 + sy * 4 + sx // 2] >> (4 if sx & 1 else 0)) & 0xF
                    im.putpixel((col * 8 + x, row * 8 + y), cols[px] if px < len(cols) else (255, 0, 255))
    im = im.resize((720, 480), Image.NEAREST)
    out.parent.mkdir(parents=True, exist_ok=True)
    im.save(out)
    print(f"[preview] {out}")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", type=Path)
    args = ap.parse_args()

    tiles, front, front2 = build()
    if args.preview:
        preview(tiles, front, args.preview)
        return 0

    ASSET_TILES.write_bytes(tiles)
    ASSET_FRONT.write_bytes(front)
    ASSET_FRONT2.write_bytes(front2)
    PATCH_ASM.write_text(
        "; generated by scripts/tiles/trainer_card_front_cn.py\n"
        "; JP card tileset + 30-col front/front2 maps with CN label cells\n"
        ".org 0x0838852C\n"
        '    .incbin "./assets/trainer_card_front_cn_tiles.bin"\n'
        ".org 0x0838A0C0\n"
        '    .incbin "./assets/trainer_card_front_cn_map.bin"\n'
        ".org 0x0838AA20\n"
        '    .incbin "./assets/trainer_card_front2_cn_map.bin"\n',
        encoding="utf-8",
    )
    print(f"[out] {ASSET_TILES}\n[out] {ASSET_FRONT}\n[out] {ASSET_FRONT2}\n[out] {PATCH_ASM}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
