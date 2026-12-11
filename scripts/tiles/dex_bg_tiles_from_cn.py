# -*- coding: utf-8 -*-
"""图鉴 BG 页签/标题：按 tile 索引直接改写 JP tileset（0x0837C0D4）。

不做任何层渲染/擦字/PNG 往返：BG 的字就在 8x8 tile 的调色板索引数据里。
CN 版在相同/相邻 tile 号上已有中文，索引体系一致（bg/ink/shadow 同号）：

  标题      CN 0x10..0x1E  → JP 0x10..0x1E   （直接搬，5 字在 0x15..0x19）
  分布      CN 0x32..0x34 / 0x42..0x44 → JP 同号
  叫声      CN 0x38..0x3A / 0x48..0x4A → JP 0x3B..0x3D / 0x4B..0x4D
            （JP 5 个文字槽，中文 3 槽居中；JP 0x3A/0x3E = 0x31 空白，0x4A/0x4E = 0x41 空白）
  体型      CN 0x35..0x37 / 0x45..0x47 → JP 0x36..0x38 / 0x46..0x48
            （JP 0x35/0x39 = 0x31，0x45/0x49 = 0x41）
  返回(B)   CN 0x14A..0x14C / 0x16A..0x16C → JP 0x21..0x23 / 0x24..0x26
  红胶囊返回 CN 0x14A..0x14C / 0x16A..0x16C 的字形掩模 → JP 0x5B..0x5D / 0x5F,0x2D,0x2E
            （CN 墨 9 / 阴影 5 → JP 墨 F / 阴影 2；背景用 JP 行背景 4/4/6/B）

输出：work/_dex_bg_labels/tiles_idx.bin（0x2000 raw）与 .lz77（lz77_swap）。
⚠ 覆盖 hook/assets/dex_tabs_tiles.bin 后，必须再跑
  scripts/tiles/dex_info_labels.py --apply，补身高/体重 tile 与 info page map。
"""
from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src" / "util"))
import tiles_patcher as tp  # noqa: E402

JP_ROM = ROOT / "roms" / "origin" / "POKEMON_RUBY_AXVJ00.gba"
CN_ROM = ROOT / "roms" / "translated" / "宝可梦红宝石美版汉化.gba"
JP_TILESET = 0x0837C0D4
CN_TILESET = 0x086B61D0
OUT = ROOT / "work" / "_dex_bg_labels"


def gett(buf, tile):
    return bytes(buf[tile * 32:(tile + 1) * 32])


def idx(buf, tile, x, y):
    b = buf[tile * 32 + y * 4 + x // 2]
    return (b >> 4) if (x & 1) else (b & 0x0F)


def put(dst, tile, x, y, v):
    off = tile * 32 + y * 4 + x // 2
    b = dst[off]
    dst[off] = ((b & 0x0F) | ((v & 0xF) << 4)) if (x & 1) else ((b & 0xF0) | (v & 0xF))


def copy_tile(dst, jp_tile, cn_buf, cn_tile):
    dst[jp_tile * 32:(jp_tile + 1) * 32] = gett(cn_buf, cn_tile)


def author_from_cn(dst, jp_tile, cn_buf, cn_tile, bg_rows, ink_map):
    """JP 槽位按行背景铺底，再把 CN 汉字墨迹/阴影按 ink_map 映射写进去。"""
    for y in range(8):
        for x in range(8):
            v = idx(cn_buf, cn_tile, x, y)
            if v in ink_map:
                put(dst, jp_tile, x, y, ink_map[v])
            else:
                put(dst, jp_tile, x, y, bg_rows[jp_tile_is_bottom(jp_tile)][y])


def jp_tile_is_bottom(t):
    # 本次用到的下排 tile 都是 0x24..0x26 / 0x2D,0x2E / 0x4B..0x4E 等
    return t in (0x24, 0x25, 0x26, 0x2D, 0x2E, 0x4A, 0x4B, 0x4C, 0x4D, 0x4E)


def main() -> int:
    jp = JP_ROM.read_bytes()
    cn = CN_ROM.read_bytes()
    jt = bytearray(tp.lz77_decompress(jp[JP_TILESET - 0x08000000:], swap=True))
    ct = tp.lz77_decompress(cn[CN_TILESET - 0x08000000:], swap=True)
    assert len(jt) == 0x2000 and len(ct) == 0x3000

    # 1) 标题：CN 0x10..0x1E 直接覆盖（CN tilemap row1 与 JP 同号同位置）
    for t in range(0x10, 0x1F):
        copy_tile(jt, t, ct, t)

    # 2) 分布：CN 与 JP 同号
    for t in (0x32, 0x33, 0x34, 0x42, 0x43, 0x44):
        copy_tile(jt, t, ct, t)

    # 3) 叫声：CN 0x38..0x3A/0x48..0x4A → JP 0x3B..0x3D/0x4B..0x4D
    for i in range(3):
        copy_tile(jt, 0x3B + i, ct, 0x38 + i)
        copy_tile(jt, 0x4B + i, ct, 0x48 + i)
    copy_tile(jt, 0x3A, ct, 0x31)   # 空白内衬（同 0x31）
    copy_tile(jt, 0x3E, ct, 0x31)
    copy_tile(jt, 0x4A, ct, 0x41)
    copy_tile(jt, 0x4E, ct, 0x41)

    # 4) 体型：CN 0x35..0x37/0x45..0x47 → JP 0x36..0x38/0x46..0x48
    for i in range(3):
        copy_tile(jt, 0x36 + i, ct, 0x35 + i)
        copy_tile(jt, 0x46 + i, ct, 0x45 + i)
    copy_tile(jt, 0x35, ct, 0x31)
    copy_tile(jt, 0x39, ct, 0x31)
    copy_tile(jt, 0x45, ct, 0x41)
    copy_tile(jt, 0x49, ct, 0x41)

    # 5) 地图页灰胶囊「返回」：JP 0x21..0x23 / 0x24..0x26（背景索引 7）
    #    CN「返回」墨迹在屏幕 x=206..229、y=3..12；按屏幕坐标落到 dy 4..13，
    #    墨 9 / 阴影 5 保持原索引（bank2 下 = 白 / 深蓝灰）。
    bg_gray = 7
    jp_top = (0x21, 0x22, 0x23)
    jp_bottom = (0x24, 0x25, 0x26)
    for dx in range(24):
        sx = 206 + dx
        for dy in range(16):
            sy = dy - 1
            if 3 <= sy <= 12:
                base = 0x149 if sy < 8 else 0x169
                src = idx(ct, base + (sx // 8 - 25), sx % 8, sy % 8) if sx < 232 else 0
                v = src if src in (9, 5) else bg_gray
            else:
                v = bg_gray
            if dy < 8:
                put(jt, jp_top[dx // 8], dx % 8, dy, v)
            else:
                put(jt, jp_bottom[dx // 8], dx % 8, dy - 8, v)

    # 6) 红色胶囊「返回」：JP 上排 0x5B,0x5C,0x5D；下排 0x5F,0x2D,0x2E
    #    （158 map row1 cols24..26 = 0x5F,0x2D,0x2E）
    #    CN「返回」墨迹在屏幕 x=206..229、y=3..12，按屏幕坐标落到 dy 4..13；
    #    CN 墨 9 / 阴影 5 → JP 墨 F(15) / 阴影 2；背景用 JP 红胶囊行背景 4/4/6/B。
    bg_by_row = [4, 4, 6] + [0xB] * 12 + [6]      # dy 0..15
    ink_map = {9: 0xF, 5: 2}
    jp_top = (0x5B, 0x5C, 0x5D)
    jp_bottom = (0x5F, 0x2D, 0x2E)
    for dx in range(24):
        sx = 206 + dx
        for dy in range(16):
            sy = dy - 1
            if 3 <= sy <= 12:
                # 上半 (sy<8) 在 tile row0 = 0x149..0x14D；下半在 row1 = 0x169..0x16D
                base = 0x149 if sy < 8 else 0x169
                src = idx(ct, base + (sx // 8 - 25), sx % 8, sy % 8) if sx < 232 else 0
                v = ink_map.get(src, bg_by_row[dy])
            else:
                v = bg_by_row[dy]
            if dy < 8:
                put(jt, jp_top[dx // 8], dx % 8, dy, v)
            else:
                put(jt, jp_bottom[dx // 8], dx % 8, dy - 8, v)

    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "tiles_idx.bin").write_bytes(bytes(jt))
    comp = tp.lz77_compress(bytes(jt), swap=True)
    (OUT / "tiles_idx.lz77").write_bytes(comp)
    slot = tp.find_lz77_size(jp, JP_TILESET - 0x08000000)
    changed = [t for t in range(256)
               if gett(jt, t) != gett(tp.lz77_decompress(jp[JP_TILESET - 0x08000000:], swap=True), t)]
    print(f"changed tiles {len(changed)}: {' '.join(f'{t:02X}' for t in changed)}")
    print(f"recompressed {len(comp)}B / slot {slot}B  ({'OK in place' if len(comp) <= slot else 'OVERFLOW'})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
