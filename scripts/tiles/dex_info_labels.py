# -*- coding: utf-8 -*-
"""图鉴信息页 BG3「たかさ / おもさ」→ NORMAL 12px 中文 tile。

实测链路（GDB LZ77VramJP）：
  0x0808C0DE  LZ77 0x0837C0D4 -> 0x06000000   (dex tileset)
  0x0808C0E6  LZ77 0x0837BC5C -> 0x06007800   (info page BG3 map)

map 解压 0x500，标签格：
  たかさ  top 0x1D8/0x1DA/0x1DC  bottom 0x218/0x21A/0x21C
  おもさ  top 0x258/0x25A/0x25C  bottom 0x298/0x29A/0x29C
条目 0x1050..0x1059，palette bank 4。

修法：
  - 用 normal.bdf 的 16x16 字形（实际墨迹 11x11）渲染成 24x16：
    第一个字 x=0，第二个字 x=12，y=0；背景 1、墨 15、阴影 3。
  - 身高覆盖原 たかさ 的 0x50..0x55；体重覆盖 0x56..0x59，
    第三列单独用 0xC0/0xC1。
  - 改 map 的体重 6 个 halfword 到 0x1056/0x1057/0x10C0/
    0x1058/0x1059/0x10C1。
  - tileset 追加 12 个 tile，map 重压，分别写回 hook 资产。

输出：
  hook/assets/dex_tabs_tiles.bin       (tileset，含标题/页签 + 身高/体重)
  hook/assets/dex_info_labels_map.bin  (info page map)

顺序：先跑 scripts/tiles/dex_bg_tiles_from_cn.py（标题/页签），
      再跑本脚本 --apply（身高/体重）。
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src" / "util"))
import tiles_patcher as tp  # noqa: E402

ORIGIN_ROM = ROOT / "roms" / "origin" / "POKEMON_RUBY_AXVJ00.gba"
TILESET_ASSET = ROOT / "configs" / "POKEMON_RUBY_AXVJ00" / "hook" / "assets" / "dex_tabs_tiles.bin"
MAP_ASSET = ROOT / "configs" / "POKEMON_RUBY_AXVJ00" / "hook" / "assets" / "dex_info_labels_map.bin"
BDF = ROOT / "configs" / "POKEMON_RUBY_AXVJ00" / "fonts" / "normal.bdf"

MAP_ADDR = 0x0837BC5C
MAP_SLOT_ADDR = MAP_ADDR
TILESET_ADDR = 0x0837C0D4

BG, INK, SHADOW = 0x1, 0xF, 0x3

# map halfword offsets for each label row
LABEL_MAP_OFFSETS = {
    "height": (0x1D8, 0x1DA, 0x1DC, 0x218, 0x21A, 0x21C),
    "weight": (0x258, 0x25A, 0x25C, 0x298, 0x29A, 0x29C),
}
LABEL_TILES = {
    # 身高复用原 たかさ 的 0x50..0x55（覆盖）；体重用 0x56..0x59，
    # 第三列单独用 0xC0/0xC1（0x5A/0x5B 被红胶囊占用）。
    "height": (0x50, 0x51, 0x52, 0x53, 0x54, 0x55),
    "weight": (0x56, 0x57, 0xC0, 0x58, 0x59, 0xC1),
}
LABEL_CHARS = {
    "height": (0x8EAB, 0x9AD8),  # 身高
    "weight": (0x4F53, 0x91CD),  # 体重
}


def _parse_glyphs(path: Path, codepoints: set[int]) -> dict[int, list[int]]:
    lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    out: dict[int, list[int]] = {}
    i = 0
    while i < len(lines):
        if not lines[i].startswith("STARTCHAR"):
            i += 1
            continue
        enc = None
        bitmap: list[int] = []
        i += 1
        while i < len(lines) and not lines[i].startswith("ENDCHAR"):
            if lines[i].startswith("ENCODING"):
                enc = int(lines[i].split()[1])
            elif lines[i].startswith("BITMAP"):
                i += 1
                while i < len(lines) and not lines[i].startswith("ENDCHAR"):
                    bitmap.append(int(lines[i].strip(), 16))
                    i += 1
                break
            i += 1
        if enc in codepoints:
            out[enc] = bitmap
    missing = codepoints - set(out)
    if missing:
        raise SystemExit(f"BDF missing codepoints: {sorted(hex(c) for c in missing)}")
    return out


def _render_label(rows_a: list[int], rows_b: list[int]) -> list[list[int]]:
    """24x16 palette indices for two 16x16 NORMAL glyph cells at x=0 / x=12."""
    ink = [[0] * 24 for _ in range(16)]
    for ci, rows in enumerate((rows_a, rows_b)):
        x0 = ci * 12
        for y in range(16):
            val = rows[y] if y < len(rows) else 0
            for x in range(16):
                if val & (0x8000 >> x):
                    gx = x0 + x
                    if gx < 24:
                        ink[y][gx] = 1
    shadow = [[0] * 24 for _ in range(16)]
    for y in range(16):
        for x in range(24):
            if ink[y][x] and x + 1 < 24 and y + 1 < 16 and not ink[y + 1][x + 1]:
                shadow[y + 1][x + 1] = 1
    pix = [[BG] * 24 for _ in range(16)]
    for y in range(16):
        for x in range(24):
            if shadow[y][x]:
                pix[y][x] = SHADOW
            if ink[y][x]:
                pix[y][x] = INK
    return pix


def _pack_tile(pix: list[list[int]]) -> bytes:
    out = bytearray(32)
    for y in range(8):
        for x in range(8):
            v = pix[y][x] & 0xF
            off = y * 4 + x // 2
            if x & 1:
                out[off] = (out[off] & 0x0F) | (v << 4)
            else:
                out[off] = (out[off] & 0xF0) | v
    return bytes(out)


def _split_tiles(pix: list[list[int]]) -> list[bytes]:
    tiles: list[bytes] = []
    for ty in range(2):
        for tx in range(3):
            block = [row[tx * 8:tx * 8 + 8] for row in pix[ty * 8:ty * 8 + 8]]
            tiles.append(_pack_tile(block))
    return tiles


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true",
                    help="overwrite hook assets")
    a = ap.parse_args()

    origin = ORIGIN_ROM.read_bytes()
    tiles = bytearray(tp.lz77_decompress(TILESET_ASSET.read_bytes(), swap=True))
    if len(tiles) != 0x2000:
        raise SystemExit(f"tileset must be 0x2000, got 0x{len(tiles):X}")
    bg_map = bytearray(tp.lz77_decompress(
        origin[MAP_ADDR - 0x08000000:], swap=True))
    if len(bg_map) != 0x500:
        raise SystemExit(f"map must be 0x500, got 0x{len(bg_map):X}")

    glyphs = _parse_glyphs(BDF, {cp for pair in LABEL_CHARS.values() for cp in pair})
    changed: list[int] = []
    for key in ("height", "weight"):
        pix = _render_label(glyphs[LABEL_CHARS[key][0]], glyphs[LABEL_CHARS[key][1]])
        tiles_out = _split_tiles(pix)
        for idx, body in zip(LABEL_TILES[key], tiles_out):
            tiles[idx * 32:(idx + 1) * 32] = body
            changed.append(idx)
        for off, idx in zip(LABEL_MAP_OFFSETS[key], LABEL_TILES[key]):
            bg_map[off:off + 2] = (0x1000 | idx).to_bytes(2, "little")

    map_comp = tp.lz77_compress(bytes(bg_map), swap=True)
    tiles_comp = tp.lz77_compress(bytes(tiles), swap=True)
    map_slot = tp.find_lz77_size(origin, MAP_SLOT_ADDR - 0x08000000)
    tile_slot = tp.find_lz77_size(origin, TILESET_ADDR - 0x08000000)
    print(f"changed tiles: {' '.join(f'{t:02X}' for t in changed)}")
    print(f"map  {len(map_comp)}B / slot {map_slot}B  "
          f"({'OK' if len(map_comp) <= map_slot else 'OVERFLOW'})")
    print(f"tiles {len(tiles_comp)}B / slot {tile_slot}B  "
          f"({'OK' if len(tiles_comp) <= tile_slot else 'OVERFLOW'})")
    if len(map_comp) > map_slot or len(tiles_comp) > tile_slot:
        raise SystemExit("compressed asset does not fit its original slot")
    if a.apply:
        MAP_ASSET.write_bytes(map_comp)
        TILESET_ASSET.write_bytes(tiles_comp)
        print(f"[apply] {MAP_ASSET}")
        print(f"[apply] {TILESET_ASSET}")
    else:
        out = ROOT / "work" / "_dex_info_labels"
        out.mkdir(parents=True, exist_ok=True)
        (out / "map.lz77").write_bytes(map_comp)
        (out / "map.bin").write_bytes(bg_map)
        (out / "tiles.lz77").write_bytes(tiles_comp)
        (out / "tiles.bin").write_bytes(tiles)
        print(f"[out] {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
