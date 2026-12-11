#!/usr/bin/env python3
"""
tiles_patcher.py - GBA ROM 图形导出导入工具

支持格式: 4bpp, 8bpp, 1bpp, palette, tilemap, raw
支持压缩: none, lz77, lz77_swap, auto
"""
import argparse
import json
import os
import struct
import sys
from pathlib import Path

from PIL import Image

# ─────────────────────────────────────────────
# LZ77 压缩解压
# ─────────────────────────────────────────────

def lz77_decompress(data: bytes, swap: bool = False) -> bytes:
    """
    解压 GBA LZ77 数据。

    swap=False: 标准 LZ77
        clen = (hi >> 4) + 3, coff = ((hi & 0xF) << 8) | lo + 1
    swap=True: Ruby JP 交换版
        clen = (lo >> 4) + 3, coff = ((lo & 0xF) << 8) | hi + 1
    """
    if len(data) < 4 or data[0] != 0x10:
        raise ValueError(f"不是 LZ77 数据 (首字节=0x{data[0]:02X}, 需要 0x10)")
    dst_size = data[1] | (data[2] << 8) | (data[3] << 16)
    dst = bytearray()
    src = 4
    while len(dst) < dst_size and src < len(data):
        flags = data[src]; src += 1
        for _ in range(8):
            if len(dst) >= dst_size:
                break
            if src >= len(data):
                break
            if flags & 0x80:
                if src + 1 >= len(data):
                    break
                if swap:
                    lo, hi = data[src], data[src + 1]
                    clen = ((lo >> 4) & 0xF) + 3
                    coff = (((lo & 0xF) << 8) | hi) + 1
                else:
                    lo, hi = data[src], data[src + 1]
                    clen = ((hi >> 4) & 0xF) + 3
                    coff = (((hi & 0xF) << 8) | lo) + 1
                src += 2
                if coff == 0 or len(dst) < coff:
                    raise ValueError(
                        f" LZ77 bad back-ref at dst={len(dst)}: "
                        f"coff={coff} clen={clen}"
                    )
                for _ in range(clen):
                    if len(dst) >= dst_size:
                        break
                    dst.append(dst[-coff])
            else:
                dst.append(data[src])
                src += 1
            flags <<= 1
    if len(dst) != dst_size:
        raise ValueError(
            f"LZ77 解压大小不匹配: 期望 {dst_size}, 得到 {len(dst)}"
        )
    return bytes(dst)


def _lz77_find_matches(data: bytes) -> list:
    """为每个位置查找候选匹配 (len 3..18, dist <= 0xFFF)。

    返回与 data 等长的列表，每项为 [(len, dist), ...] 或 None。
    每个位置最多保留 _LZ77_MAX_MATCHES 个 (按 len 降序)。
    """
    n = len(data)
    matches = [None] * n
    if n < 6:
        return matches
    table = {}
    for i in range(n - 2):
        table.setdefault(data[i:i + 3], []).append(i)
    for i in range(n - 2):
        cands = table.get(data[i:i + 3])
        if not cands:
            continue
        best = []
        for j in cands:
            if j >= i:
                break
            dist = i - j
            if dist > 0xFFF:
                continue
            # 游戏解压器不支持 dist=1 (RLE) 回引, 只复制首字节后出错
            if dist < 2:
                continue
            m = 0
            maxl = min(18, n - i)
            while m < maxl and data[j + m] == data[i + m]:
                m += 1
            if m >= 3:
                if not best or m > best[-1][0]:
                    best.append((m, dist))
                    if len(best) > _LZ77_MAX_MATCHES:
                        best.pop(0)
        if best:
            matches[i] = best
    return matches


_LZ77_MAX_MATCHES = 12


def lz77_compress(data: bytes, swap: bool = False) -> bytes:
    """
    LZ77 压缩 (最优解析)。

    用动态规划在字面量与回引之间选择代价最小的解析，使输出尽量小，
    以便能放回原始数据槽 (避免触发搬迁导致游戏读不到新数据)。
    最小匹配长度: 3 字节；最大 18；距离上限 0xFFF。
    """
    if not data:
        return struct.pack("<I", 0x10) + b"\x00\x00\x00"

    dst_size = len(data)
    matches = _lz77_find_matches(data)

    # DP: dp[i] = 编码 data[i:] 的最小字节数 (含 flag 字节均摊 1/8)
    INF = float("inf")
    dp = [INF] * (dst_size + 1)
    dp[dst_size] = 0
    choice = [None] * dst_size
    flag_cost = 1 / 8
    for i in range(dst_size - 1, -1, -1):
        best = dp[i + 1] + 1 + flag_cost
        bestc = (0, 1, 0)  # (kind, length, dist); kind 0=literal 1=match
        for (m, dist) in matches[i] or []:
            c = dp[i + m] + 2 + flag_cost
            if c < best:
                best = c
                bestc = (1, m, dist)
        dp[i] = best
        choice[i] = bestc

    # 重建输出
    compressed = bytearray()
    src = 0
    while src < dst_size:
        flag_pos = len(compressed)
        compressed.append(0)
        flags = 0
        for bit in range(8):
            if src >= dst_size:
                break
            kind, length, dist = choice[src]
            if kind:
                flags |= (0x80 >> bit)
                length_field = length - 3
                dist_field = dist - 1
                if swap:
                    lo = ((length_field & 0xF) << 4) | ((dist_field >> 8) & 0xF)
                    hi = dist_field & 0xFF
                else:
                    lo = dist_field & 0xFF
                    hi = ((length_field & 0xF) << 4) | ((dist_field >> 8) & 0xF)
                compressed.append(lo)
                compressed.append(hi)
                src += length
            else:
                compressed.append(data[src])
                src += 1
        compressed[flag_pos] = flags

    header = struct.pack("<I", 0x10 | (dst_size << 8))
    return header + bytes(compressed)


def find_lz77_size(data: bytes, offset: int) -> int:
    """从 LZ77 数据头计算实际压缩数据大小（包含 header）。"""
    if offset >= len(data) or data[offset] != 0x10:
        return 0
    dst_size = data[offset + 1] | (data[offset + 2] << 8) | (data[offset + 3] << 16)
    src = offset + 4
    written = 0
    while written < dst_size and src < len(data):
        flags = data[src]; src += 1
        for bit in range(8):
            if written >= dst_size:
                break
            if flags & (0x80 >> bit):
                if src + 1 >= len(data):
                    return src + 1 - offset
                lo, hi = data[src], data[src + 1]
                clen = ((lo >> 4) & 0xF) + 3
                coff = (((lo & 0xF) << 8) | hi) + 1
                src += 2
                for _ in range(clen):
                    if written >= dst_size:
                        break
                    written += 1
            else:
                src += 1
                written += 1
    return src - offset


# ─────────────────────────────────────────────
# 4bpp / 8bpp / 1bpp tile 编解码
# ─────────────────────────────────────────────

def decode_tiles(data: bytes, bpp: int, width_tiles: int, height_tiles: int,
                 count: int = 1, palette=None) -> list[Image.Image]:
    """
    将 raw tile 数据解码为 PNG 列表。

    bpp: 1, 4, 8
    每个 sprite 的尺寸 = (width_tiles * 8, height_tiles * 8) 像素
    """
    images = []
    tile_size = {1: 8, 4: 32, 6: 64, 8: 64}[bpp]
    pixels_per_byte = {1: 8, 4: 2, 8: 1}[bpp]
    sprite_w = width_tiles * 8
    sprite_h = height_tiles * 8
    tiles_per_sprite = width_tiles * height_tiles
    bytes_per_sprite = tiles_per_sprite * tile_size

    for i in range(count):
        offset = i * bytes_per_sprite
        if offset + bytes_per_sprite > len(data):
            break
        img = Image.new("RGBA", (sprite_w, sprite_h), (0, 0, 0, 0))
        tile_idx = 0
        for ty in range(0, sprite_h, 8):
            for tx in range(0, sprite_w, 8):
                tile_data = data[offset + tile_idx * tile_size:
                                 offset + (tile_idx + 1) * tile_size]
                if bpp == 4:
                    _decode_tile_4bpp(img, tile_data, tx, ty, palette)
                elif bpp == 8:
                    _decode_tile_8bpp(img, tile_data, tx, ty, palette)
                elif bpp == 1:
                    _decode_tile_1bpp(img, tile_data, tx, ty)
                tile_idx += 1
        images.append(img)
    return images


def _decode_tile_4bpp(img, tile_data, tx, ty, palette):
    for row in range(8):
        for col in range(0, 8, 2):
            b = tile_data[row * 4 + col // 2]
            px0 = b & 0xF
            px1 = (b >> 4) & 0xF
            if palette and px0 < len(palette):
                r, g, b_ = palette[px0]
                if px0 > 0 or (r, g, b_) != (0, 0, 0):
                    img.putpixel((tx + col, ty + row), (r, g, b_, 255 if px0 > 0 else 0))
            if palette and px1 < len(palette):
                r, g, b_ = palette[px1]
                if px1 > 0 or (r, g, b_) != (0, 0, 0):
                    img.putpixel((tx + col + 1, ty + row), (r, g, b_, 255 if px1 > 0 else 0))


def _decode_tile_8bpp(img, tile_data, tx, ty, palette):
    for row in range(8):
        for col in range(8):
            idx = tile_data[row * 8 + col]
            if palette and idx < len(palette) and idx > 0:
                r, g, b_ = palette[idx]
                img.putpixel((tx + col, ty + row), (r, g, b_, 255))


def _decode_tile_1bpp(img, tile_data, tx, ty):
    for row in range(8):
        b = tile_data[row]
        for col in range(8):
            if b & (0x80 >> col):
                img.putpixel((tx + col, ty + row), (255, 255, 255, 255))


def encode_tiles_4bpp(images: list[Image.Image], width_tiles: int,
                      height_tiles: int) -> bytes:
    """将 PNG 列表编码为 4bpp raw tile 数据。"""
    result = bytearray()
    for img in images:
        for ty in range(0, img.height, 8):
            for tx in range(0, img.width, 8):
                for row in range(8):
                    byte = 0
                    for col in range(0, 8, 2):
                        p0 = img.getpixel((tx + col, ty + row))
                        p1 = img.getpixel((tx + col + 1, ty + row))
                        idx0 = p0[3] > 0 if len(p0) == 4 else True
                        idx1 = p1[3] > 0 if len(p1) == 4 else True
                        byte = (idx1 << 4) | idx0
                        result.append(byte)
    return bytes(result)


def encode_tiles_4bpp_from_raw(images: list[Image.Image], width_tiles: int,
                               height_tiles: int, palette: list) -> bytes:
    """
    将 PNG 列表编码为 4bpp raw tile 数据，使用 palette 索引匹配。
    找不到匹配颜色时回退到最接近的颜色。
    """
    result = bytearray()
    for img in images:
        for ty in range(0, img.height, 8):
            for tx in range(0, img.width, 8):
                for row in range(8):
                    byte = 0
                    for col in range(0, 8, 2):
                        p0 = img.getpixel((tx + col, ty + row))
                        p1 = img.getpixel((tx + col + 1, ty + row))
                        idx0 = _find_nearest_color(p0[:3], palette, exclude_index_zero=True) if p0[3] > 0 else 0
                        idx1 = _find_nearest_color(p1[:3], palette, exclude_index_zero=True) if p1[3] > 0 else 0
                        byte = ((idx1 & 0xF) << 4) | (idx0 & 0xF)
                        result.append(byte)
    return bytes(result)


def encode_tiles_8bpp_from_raw(images: list[Image.Image], width_tiles: int,
                               height_tiles: int, palette: list) -> bytes:
    """
    将 PNG 列表编码为 8bpp raw tile 数据，使用 palette 索引匹配。
    每个像素 → palette 最近色索引 → 1 字节。
    """
    result = bytearray()
    for img in images:
        for ty in range(0, img.height, 8):
            for tx in range(0, img.width, 8):
                for row in range(8):
                    for col in range(8):
                        p = img.getpixel((tx + col, ty + row))
                        if p[3] == 0:
                            result.append(0)
                        else:
                            idx = _find_nearest_color(p[:3], palette, exclude_index_zero=False)
                            result.append(idx)
    return bytes(result)


def _find_nearest_color(rgb, palette, exclude_index_zero=False):
    best_idx = 0
    best_dist = float("inf")
    start = 1 if exclude_index_zero else 0
    for i in range(start, len(palette)):
        r, g, b = palette[i]
        dist = (rgb[0] - r) ** 2 + (rgb[1] - g) ** 2 + (rgb[2] - b) ** 2
        if dist < best_dist:
            best_dist = dist
            best_idx = i
            if dist == 0:
                break
    return best_idx


def _color_distance(c1, c2):
    """平方欧氏 RGB 距离，越小越相似。"""
    return (c1[0] - c2[0]) ** 2 + (c1[1] - c2[1]) ** 2 + (c1[2] - c2[2]) ** 2


def match_palette_color(rgb, palette):
    """在调色板中寻找与 rgb 最相似的颜色 (RGB 距离最小)。

    返回 (index, dist): index 为最近调色板条目，dist 为平方距离。
    """
    best_idx = 0
    best_dist = float("inf")
    for i, pc in enumerate(palette):
        d = _color_distance(rgb, pc)
        if d < best_dist:
            best_dist = d
            best_idx = i
            if d == 0:
                break
    return best_idx, best_dist


def normalize_images_to_palette(images, palette, threshold=None):
    """按相似度把 PNG 的不透明像素吸附到调色板最近色。

    - alpha=0 的像素不处理 (保持透明)。
    - 不透明像素: 若最近调色板颜色距离 <= threshold (未设则总是吸附) 则替换为调色板色；
      否则保留原色。
    - 返回 (new_images, stats)。stats["changed"] 为被改像素数，
      stats["remaps"] 为 [(原色, 调色板色, 次数), ...] (按次数降序)。
    """
    new_images = []
    changed = 0
    remaps = {}
    for img in images:
        img = img.convert("RGBA")
        px = img.load()
        for y in range(img.height):
            for x in range(img.width):
                r, g, b, a = px[x, y]
                if a == 0:
                    continue
                idx, dist = match_palette_color((r, g, b), palette)
                if threshold is not None and dist > threshold:
                    continue
                nr, ng, nb = palette[idx]
                if (nr, ng, nb) != (r, g, b):
                    px[x, y] = (nr, ng, nb, 255)
                    changed += 1
                    remaps[((r, g, b), (nr, ng, nb))] = remaps.get(((r, g, b), (nr, ng, nb)), 0) + 1
        new_images.append(img)
    stats = {
        "changed": changed,
        "remaps": sorted(remaps.items()),
    }
    return new_images, stats


# ─────────────────────────────────────────────
# Palette 处理
# ─────────────────────────────────────────────

def decode_palette_gba555(data: bytes, bank_count: int = 3,
                          colors_per_bank: int = 16) -> list[list[tuple]]:
    """解码 GBA555 调色板。返回 bank 列表，每个 bank 是 RGB 元组列表。"""
    banks = []
    for b in range(bank_count):
        bank = []
        for c in range(colors_per_bank):
            offset = (b * colors_per_bank + c) * 2
            if offset + 2 > len(data):
                break
            val = struct.unpack("<H", data[offset:offset + 2])[0]
            r = (val & 0x1F) << 3
            g = ((val >> 5) & 0x1F) << 3
            b_ = ((val >> 10) & 0x1F) << 3
            bank.append((r, g, b_))
        banks.append(bank)
    return banks


def encode_palette_gba555(banks: list[list[tuple]]) -> bytes:
    """将 RGB 调色板编码为 GBA555 字节。"""
    result = bytearray()
    for bank in banks:
        for r, g, b in bank:
            val = ((r >> 3) & 0x1F) | (((g >> 3) & 0x1F) << 5) | (((b >> 3) & 0x1F) << 10)
            result.extend(struct.pack("<H", val))
    return bytes(result)


def rgb_to_gba555_tuple(rgb: tuple[int, int, int]) -> tuple[int, int, int]:
    """Quantize 8-bit RGB to GBA555 display values (low 3 bits cleared)."""
    r, g, b = rgb
    return ((r >> 3) << 3, (g >> 3) << 3, (b >> 3) << 3)


def collect_opaque_colors(img: Image.Image) -> set[tuple[int, int, int]]:
    """Opaque non-black RGB set, quantized to GBA555."""
    out: set[tuple[int, int, int]] = set()
    img = img.convert("RGBA")
    for y in range(img.height):
        for x in range(img.width):
            r, g, b, a = img.getpixel((x, y))
            if a > 0 and (r | g | b) != 0:
                out.add(rgb_to_gba555_tuple((r, g, b)))
    return out


def extend_palette_bytes(
    pal_data: bytes,
    missing_colors: list[tuple[int, int, int]],
    *,
    bank_count: int,
    colors_per_bank: int = 16,
    used_color_indices: set[int] | None = None,
) -> tuple[bytes, int]:
    """
    把缺色写入原调色板副本的空闲槽（不改原址）。
    空闲 = 未被 used_color_indices 引用的槽（默认保留 0）；不够则报错。
    返回 (新调色板字节, 新增色数)。
    """
    flat = list(palette_to_rgb_list(pal_data, bank_count=bank_count,
                                    colors_per_bank=colors_per_bank))
    n = len(flat)
    if n == 0:
        raise ValueError("调色板为空，无法扩展")
    used = set(used_color_indices or [])
    used.add(0)
    free_slots = [i for i in range(1, n) if i not in used]
    # 已有色（555）→ 槽
    have = {rgb_to_gba555_tuple(c): i for i, c in enumerate(flat)}
    added = 0
    for col in missing_colors:
        key = rgb_to_gba555_tuple(col)
        if key in have:
            continue
        if not free_slots:
            raise ValueError(
                f"缺色 {len(missing_colors)} 超过空闲槽 {added + len(free_slots)}，"
                "无法写入新调色板"
            )
        slot = free_slots.pop(0)
        flat[slot] = key
        have[key] = slot
        added += 1
    banks: list[list[tuple]] = []
    for b in range(bank_count):
        lo = b * colors_per_bank
        banks.append(flat[lo:lo + colors_per_bank])
    # 保持原字节长度（末尾不足用 0）
    encoded = encode_palette_gba555(banks)
    if len(encoded) < len(pal_data):
        encoded = encoded + b"\x00" * (len(pal_data) - len(encoded))
    elif len(encoded) > len(pal_data):
        encoded = encoded[: len(pal_data)]
    return encoded, added


def patch_pointers_to_target(
    rom: bytearray, old_gba: int, new_gba: int, *, label: str = ""
) -> int:
    """把 ROM 中所有指向 old_gba 的 4B 小端指针改为 new_gba。返回改写次数。"""
    old_b = struct.pack("<I", old_gba & 0xFFFFFFFF)
    new_b = struct.pack("<I", new_gba & 0xFFFFFFFF)
    n = 0
    for i in range(0, len(rom) - 3, 4):
        if rom[i:i + 4] == old_b:
            rom[i:i + 4] = new_b
            n += 1
            print(f"  指针{label}: 0x{offset_to_gba_address(i):08X} → 0x{new_gba:08X}")
    return n


def palette_to_rgb_list(data: bytes, bank_count: int = 3,
                        colors_per_bank: int = 16) -> list[tuple]:
    """将 GBA555 调色板展平为单一 RGB 列表。"""
    banks = decode_palette_gba555(data, bank_count, colors_per_bank)
    flat = []
    for bank in banks:
        flat.extend(bank)
    return flat


def render_palette_image(palette: list[tuple], colors_per_row: int = 16,
                         cell_size: int = 16) -> Image.Image:
    """将调色板渲染为可视化 PNG。"""
    n = len(palette)
    if n == 0:
        return Image.new("RGBA", (1, 1), (0, 0, 0, 0))
    rows = (n + colors_per_row - 1) // colors_per_row
    w = max(colors_per_row * cell_size, 1)
    h = max(rows * cell_size, 1)
    img = Image.new("RGB", (w, h), (128, 128, 128))
    for i, (r, g, b) in enumerate(palette):
        x = (i % colors_per_row) * cell_size
        y = (i // colors_per_row) * cell_size
        for dy in range(cell_size):
            for dx in range(cell_size):
                img.putpixel((x + dx, y + dy), (r, g, b))
    return img


# ─────────────────────────────────────────────
# ROM 工具
# ─────────────────────────────────────────────

def load_compose_palette_banks(rom: bytes, compose: dict | None,
                               fallback_flat=None, fallback_banks=None):
    """compose.palette_banks: {bank: '0xADDR'} → 逐 bank 从 ROM 读 32B 调色板。

    背景（BG）图层的 tilemap 每个格子可以带自己的 palbank（entry bit12-15），
    所以一个画面常常引用多个 16 色调色板，而且它们在 ROM 里**不相邻**
    （实测背包 BG2：bank0=0x08397BC0，bank1=0x087F2770）。
    这个函数把每个 bank 单独读出来拼成 flat，供 decode/encode 使用。

    未配置 palette_banks 时原样返回 fallback（保持旧 preset 行为）。
    """
    pb_map = (compose or {}).get("palette_banks")
    if not pb_map:
        return fallback_flat, fallback_banks, (
            len(fallback_banks) if fallback_banks else None)
    maxb = max(int(k) for k in pb_map)
    banks = []
    for b in range(maxb + 1):
        addr = pb_map.get(b) or pb_map.get(str(b))
        if not addr:
            banks.append([(0, 0, 0)] * 16)
            continue
        off = gba_address_to_offset(_normalize_gba_addr(addr))
        banks.append(decode_palette_gba555(bytes(rom[off:off + 32]),
                                          bank_count=1)[0])
    flat = [c for bank in banks for c in bank]
    return flat, banks, len(banks)


def gba_address_to_offset(addr: int) -> int:
    """GBA 地址 → 文件偏移。如果 addr < 0x08000000，视为文件偏移直接返回。"""
    if addr < 0x08000000:
        return addr
    return addr - 0x08000000


def offset_to_gba_address(off: int) -> int:
    return off + 0x08000000


def _normalize_gba_addr(addr_str) -> int:
    """将用户输入的地址统一为 GBA 地址。文件偏移自动加 0x08000000。"""
    if isinstance(addr_str, int):
        val = addr_str
    else:
        s = str(addr_str).strip()
        if s.lower().startswith("0x"):
            val = int(s, 16)
        else:
            # 纯数字：按十进制（PowerShell 常把 0x0836D268 先算成十进制再传入）
            try:
                val = int(s, 10)
            except ValueError:
                val = int(s, 16)
    if val < 0x08000000:
        val += 0x08000000
    return val


def detect_lz77(rom: bytes, offset: int) -> str:
    """检测 LZ77 类型: 'lz77', 'lz77_swap', 或 'none'。"""
    if offset >= len(rom) or rom[offset] != 0x10:
        return "none"
    dst_size = rom[offset + 1] | (rom[offset + 2] << 8) | (rom[offset + 3] << 16)
    if dst_size == 0 or dst_size > 0x100000:
        return "none"

    for swap in [False, True]:
        try:
            result = lz77_decompress(rom[offset:offset + 0x100000], swap=swap)
            if len(result) == dst_size:
                return "lz77_swap" if swap else "lz77"
        except Exception:
            continue
    return "none"


def _align_up(n: int, align: int) -> int:
    if align <= 1:
        return n
    return (n + (align - 1)) // align * align


def find_free_space(rom: bytearray, needed: int, start: int = 0x09200000,
                    fill: int = 0xFF, align: int = 4) -> int:
    """
    在 ROM 中查找空闲空间。默认从字库 Sym 之后的扩展区开始（VMA 0x09200000）。
    如果 start 超出 ROM 范围，返回文件末尾对应 GBA 地址（调用者负责扩展 ROM）。
    返回 GBA 地址（默认 4 字节对齐；未对齐重定位会导致标题横幅等解压花屏）。
    找不到返回 -1。
    """
    align = max(1, int(align))
    start_off = gba_address_to_offset(start) if start >= 0x08000000 else start
    if start_off >= len(rom):
        # start 已在文件之外: 直接追加到文件末尾 (调用者负责扩展 ROM)。
        # 不要返回 start 本身 —— 如 0x09000000 处于 16MB 边界，超出原卡带容量时
        # 游戏/模拟器读不到，会导致图标花屏/崩溃。
        return offset_to_gba_address(_align_up(len(rom), align))

    run_start = -1
    for i in range(start_off, len(rom)):
        if rom[i] == fill:
            if run_start == -1:
                run_start = i
            aligned = _align_up(run_start, align)
            # 对齐可能跳进非 fill；要求 [aligned, aligned+needed) 仍在本段 fill 内
            if aligned >= run_start and i - aligned + 1 >= needed:
                # 确认 aligned..i 全是 fill（run 连续即可）
                if aligned + needed - 1 <= i:
                    return offset_to_gba_address(aligned)
        else:
            run_start = -1

    # No contiguous run of `needed` fill bytes found from start onward.
    # Fall back to appending at the end of the file (caller extends ROM).
    # NOTE: never return `start` here — on a post-build ROM that region may
    # already hold data (e.g. font incbin at 0x09000000) and returning it
    # would silently corrupt that data.
    return offset_to_gba_address(_align_up(len(rom), align))


def _normalize_import_addresses(raw_addrs) -> set[int] | None:
    """Parse repeated --address values into a set of GBA addrs; None = no filter."""
    if not raw_addrs:
        return None
    out: set[int] = set()
    for item in raw_addrs:
        for part in str(item).replace(",", " ").split():
            if not part:
                continue
            out.add(_normalize_gba_addr(part) if isinstance(part, str) else int(part))
    return out


def _inplace_slot_bytes(addr: int, lz_size: int, neighbor_addrs: list[int]) -> int:
    """
    原地写入上限：不超过 LZ 原长，也不越过下一已知图块地址。
    标题 Logo(0x0836D268) 与横幅(0x0836EC6C) 原盘仅隔 2B，超槽必须重定位。
    """
    slot = max(0, int(lz_size))
    next_addrs = [a for a in neighbor_addrs if a > addr]
    if next_addrs:
        gap = min(next_addrs) - addr
        if gap > 0:
            slot = min(slot, gap)
    return slot


def scan_pointer_sources(rom: bytes, target_offset: int,
                         max_scan: int = 0x100000) -> list[int]:
    """
    扫描 ROM 中所有指向 target_offset 的指针。
    返回 GBA 地址列表。
    """
    target_gba = offset_to_gba_address(target_offset)
    target_bytes = struct.pack("<I", target_gba)
    sources = []
    scan_end = min(len(rom), target_offset + max_scan)
    for i in range(0, scan_end - 3, 4):
        if rom[i:i + 4] == target_bytes:
            sources.append(offset_to_gba_address(i))
    return sources


def detect_palette_bank_table(rom: bytes, sprite_count: int,
                              bank_count: int = 3) -> tuple:
    """
    尝试自动定位"每个 sprite 使用哪个调色板 bank"的表。

    背景: 有些图集 (如 Ruby/Sapphire/Emerald 的属性图标) 中，每个 sprite
    用调色板的不同 bank 上色，但表里存的是 OAM 调色板槽号 (通常 13~15，
    对应归一化 bank 0~2)，而不是归一化索引。像素 nibble 本身推不出 bank，
    必须找这张运行时表。

    启发式: 在 ROM 中搜索一段连续 `sprite_count` 字节、4 字节对齐、
    每个字节都在 [base, base+bank_count-1] 区间、且两侧不是同区间的表。
    优先从 OAM 槽号 base=13 开始 (RSE 属性图标惯例)，其次尝试 base=0。
    只接受唯一命中的 base，避免误报。

    返回 (offset, base, bank_list) 或 (None, None, None)。
    """
    n = len(rom)
    for base in (13, 0):
        lo, hi = base, base + bank_count - 1
        found = []
        for off in range(0, n - sprite_count, 4):
            window = rom[off:off + sprite_count]
            if all(lo <= b <= hi for b in window):
                prev_ok = (off == 0) or not (lo <= rom[off - 1] <= hi)
                next_ok = (off + sprite_count >= n) or not (lo <= rom[off + sprite_count] <= hi)
                if prev_ok and next_ok:
                    found.append(off)
        if len(found) == 1:
            off = found[0]
            bank_list = [rom[off + i] - base for i in range(sprite_count)]
            return off, base, bank_list
    return None, None, None


def _find_palette_via_pointers(rom: bytes, tile_ptr_offset: int) -> tuple:
    """
    通过指针表找到调色板。
    逻辑: 找到指向 tile data 的指针，然后在同一指针表中找附近的 palette 指针。
    返回 (palette_offset, banks, compression) 或 (None, 0, None)。
    """
    tile_gba = offset_to_gba_address(tile_ptr_offset)
    tile_bytes = struct.pack("<I", tile_gba)

    # 搜索指向 tile data 的指针
    for i in range(0, len(rom) - 3, 4):
        if rom[i:i + 4] == tile_bytes:
            # 找到了 tile 指针在 ROM 中的位置
            # 检查同一"表"中的其他指针 (前后各 0x20 字节，更精确)
            table_start = max(0, i - 0x20)
            table_end = min(len(rom), i + 0x20)
            candidates = []
            for j in range(table_start, table_end, 4):
                if j == i:
                    continue
                ptr_val = struct.unpack("<I", rom[j:j + 4])[0]
                # 检查是否是有效的 GBA 地址
                if 0x08000000 <= ptr_val < 0x0A000000:
                    ptr_off = ptr_val - 0x08000000
                    if ptr_off >= len(rom):
                        continue
                    # 检查是否是 LZ77 压缩的 palette
                    if rom[ptr_off] == 0x10:
                        dst_size = rom[ptr_off + 1] | (rom[ptr_off + 2] << 8) | (rom[ptr_off + 3] << 16)
                        if dst_size in [96, 64, 32, 128]:
                            for swap in [False, True]:
                                try:
                                    dec = lz77_decompress(rom[ptr_off:], swap=swap)
                                    if dec and len(dec) == dst_size and _is_valid_gba555(dec):
                                        comp = "lz77_swap" if swap else "lz77"
                                        # 优先选择第一个颜色为黑色的调色板 (更可能是正确的)
                                        if dec[0] == 0 and dec[1] == 0:
                                            return ptr_off, dst_size // 32, comp
                                        candidates.append((ptr_off, dst_size // 32, comp, 0))
                                except Exception:
                                    continue
                    # 检查是否是未压缩的 palette (96 bytes, 3 banks)
                    elif ptr_off + 96 <= len(rom):
                        chunk = rom[ptr_off:ptr_off + 96]
                        if _is_valid_gba555(chunk):
                            candidates.append((ptr_off, 3, "none", 0))
            # 返回最佳候选 (第一个颜色为黑色的优先)
            if candidates:
                return candidates[0][:3]
    return None, 0, None


def patch_pointer(rom: bytearray, ptr_offset: int, new_gba_addr: int):
    """覆写 ROM 中的指针值。"""
    rom[ptr_offset:ptr_offset + 4] = struct.pack("<I", new_gba_addr)


def _get_rom_id(rom_path: Path) -> str:
    """从 ROM 文件名提取 romId (去掉扩展名)。"""
    return rom_path.stem


def _get_export_dir(rom_path: Path) -> Path:
    """获取导出目录: work/{romId}/tiles"""
    rom_id = _get_rom_id(rom_path)
    script_dir = Path(__file__).parent
    return script_dir / "work" / rom_id / "tiles"


def _util_configs_dir() -> Path:
    return Path(__file__).resolve().parent / "configs"


def resolve_game_yaml(rom_path: Path, config: Path | None = None) -> Path:
    """``configs/<rom_stem>.yaml``；可由 ``--config`` 覆盖。"""
    if config is not None:
        return Path(config)
    cand = _util_configs_dir() / f"{_get_rom_id(rom_path)}.yaml"
    if cand.is_file():
        return cand
    raise FileNotFoundError(
        f"找不到游戏 yaml: {cand}；请传 --config"
    )


def load_tiles_presets(yaml_path: Path) -> list[dict]:
    """读取 ``tiles.presets`` 列表（每项含 id）。"""
    try:
        import yaml
    except ImportError as e:
        raise SystemExit("需要 PyYAML：pip install pyyaml") from e
    data = yaml.safe_load(yaml_path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise SystemExit(f"无效 yaml: {yaml_path}")
    tiles = data.get("tiles") or {}
    presets = tiles.get("presets") if isinstance(tiles, dict) else None
    if not isinstance(presets, list):
        raise SystemExit(f"yaml 缺少 tiles.presets: {yaml_path}")
    out: list[dict] = []
    for m in presets:
        if not isinstance(m, dict):
            continue
        mid = str(m.get("id") or "").strip()
        if not mid:
            continue
        out.append(m)
    return out


def load_tiles_preset(yaml_path: Path, preset_id: str) -> dict:
    """从 ``tiles.presets`` 按 id 取预设 dict。"""
    presets = load_tiles_presets(yaml_path)
    ids = [str(m.get("id") or "") for m in presets]
    for m in presets:
        if str(m.get("id") or "").strip() == preset_id:
            return m
    raise SystemExit(
        f"预设 '{preset_id}' 不存在于 {yaml_path}；可用: {ids}"
    )


def apply_tiles_preset_to_args(args, preset: dict) -> None:
    """把 yaml tiles 预设字段填入 export argparse namespace。"""
    args.address = preset["address"]
    args.format = preset.get("format", "4bpp")
    args.compression = preset.get("compression", "auto")
    args.palette = preset.get("palette")
    args.palette_size = int(preset.get("palette_size", 96))
    if "bank_list" in preset:
        bl = preset["bank_list"]
        if isinstance(bl, list):
            args.bank_list = ",".join(str(x) for x in bl)
        else:
            args.bank_list = bl
    else:
        args.bank_list = None
    if "pointers" in preset and preset["pointers"] is not None:
        ptrs = preset["pointers"]
        args.pointers = list(ptrs) if isinstance(ptrs, list) else [ptrs]
    else:
        args.pointers = None
    args.compose = preset.get("compose")
    args.sprite_size = preset.get("sprite_size", "8x8")
    args.count = int(preset.get("count", 1))
    # 混排尺寸：一个 tileset 被多个不同尺寸的 OAM sprite 共用时，
    # 用 sprite_layout 显式列出各段（tile_offset / tile_w / tile_h / count / bank）。
    # 给出后优先于 sprite_size+count，导出/导入都按段处理。
    args.sprite_layout = preset.get("sprite_layout")
    if preset.get("raw_size") is not None:
        args.raw_size = str(preset["raw_size"])
    else:
        args.raw_size = None
    # opt-in：标准 sprite 导入按每 sprite 的 palette bank 取 16 色切片编码。
    # 仅显式开启的 preset 生效，避免改变 type_icons 等既有结果。
    args.per_sprite_bank = bool(preset.get("per_sprite_bank"))
    if preset.get("name"):
        args.name = preset["name"]
    else:
        args.name = None


# ─────────────────────────────────────────────
# Probe (自动检测参数)
# ─────────────────────────────────────────────

_KNOWN_SPRITE_SIZES_4BPP = [
    (8, 8, 32), (16, 8, 64), (16, 16, 128),
    (32, 16, 256), (32, 32, 512), (64, 32, 1024), (64, 64, 2048),
]


def _parse_hex_string(hex_str: str) -> bytes:
    """解析 hex 字符串，支持空格、0x 前缀、换行。"""
    cleaned = hex_str.replace(" ", "").replace("\n", "").replace("\r", "")
    cleaned = cleaned.replace("0x", "").replace("0X", "")
    if len(cleaned) % 2 != 0:
        raise ValueError(f"Hex 字符串长度必须为偶数，当前: {len(cleaned)}")
    if len(cleaned) < 8:
        raise ValueError(f"Hex 字符串至少 8 个字符，当前: {len(cleaned)}")
    return bytes.fromhex(cleaned)


def _find_lz77_backwards(rom: bytes, target_offset: int,
                         max_search: int = 0x10000) -> list:
    """
    从 target_offset 向低地址搜索 LZ77 块。
    返回 [(offset, compressed_size, decompressed_size), ...]
    """
    results = []
    start = max(0, target_offset - max_search)

    for off in range(target_offset, start - 1, -1):
        if off < 0 or rom[off] != 0x10:
            continue
        # 检查 header 中的 size 是否合理
        if off + 4 > len(rom):
            continue
        dst_size = rom[off + 1] | (rom[off + 2] << 8) | (rom[off + 3] << 16)
        if dst_size == 0 or dst_size > 0x100000:
            continue

        # 尝试解压 (先 swap, 后 standard)
        for swap in [True, False]:
            try:
                dec = lz77_decompress(rom[off:], swap=swap)
                if dec and len(dec) == dst_size:
                    # 检查是否覆盖目标位置
                    if target_offset - off < len(dec):
                        comp_size = find_lz77_size(rom, off)
                        comp = "lz77_swap" if swap else "lz77"
                        results.append((off, comp_size, dst_size, comp))
                        break
            except Exception:
                continue

    return results


def _detect_bpp(data: bytes) -> int:
    """分析 nibble 分布判断 4bpp 或 8bpp。"""
    if len(data) < 32:
        return 4
    indices = set()
    for b in data[:256]:
        indices.add((b >> 4) & 0xF)
        indices.add(b & 0xF)
    if len(indices) > 8:
        return 8
    return 4


def _infer_sprite_size(decomp_size: int, bpp: int = 4):
    """根据解压大小推断 sprite 尺寸和数量。优先选数量在 1-50 的合理尺寸。"""
    candidates = []
    if bpp == 4:
        for w, h, bps in _KNOWN_SPRITE_SIZES_4BPP:
            if decomp_size % bps == 0:
                count = decomp_size // bps
                if 1 <= count <= 200:
                    candidates.append((w, h, count, bps))
    else:
        for w, h, bps in _KNOWN_SPRITE_SIZES_4BPP:
            bps_8bpp = bps * 2
            if decomp_size % bps_8bpp == 0:
                count = decomp_size // bps_8bpp
                if 1 <= count <= 200:
                    candidates.append((w, h, count, bps_8bpp))

    if not candidates:
        return 8, 8, max(1, decomp_size // 32)

    # 优先选数量在 1-50 的，且 sprite 尺寸较大的
    reasonable = [c for c in candidates if 1 <= c[2] <= 50]
    if reasonable:
        # 选 bytes_per_sprite 最大的 (即 sprite 尺寸最大的)
        best = max(reasonable, key=lambda x: x[3])
    else:
        # 回退: 选第一个
        best = candidates[0]

    return best[0], best[1], best[2]


def _is_valid_gba555(data: bytes) -> bool:
    """检查数据是否像 GBA555 调色板。"""
    if len(data) < 32 or len(data) % 2 != 0:
        return False
    has_non_zero = False
    for i in range(0, len(data), 2):
        val = data[i] | (data[i + 1] << 8)
        if val > 0x7FFF:
            return False
        if val != 0:
            has_non_zero = True
    # 必须有至少一些非零颜色 (排除全零数据)
    return has_non_zero


def _auto_palette_size(data: bytes, max_size: int = 512) -> int:
    """从 palette 数据检测实际大小（最大 max_size 字节，默认 512）。
    从 max_size 向下按 32 字节步进，返回最大的有效 GBA555 块。
    首色必须是黑色 (0x0000) 且至少 3 个非零色。
    """
    if len(data) < 32 or data[0] != 0 or data[1] != 0:
        return 96
    best = 96
    for sz in range(min(max_size, len(data)), 31, -32):
        chunk = data[:sz]
        if not _is_valid_gba555(chunk):
            continue
        unique = len(set((chunk[i], chunk[i + 1]) for i in range(0, sz, 2)))
        if unique >= 3:
            best = sz
            break
    return best


def _find_palette_near(rom: bytes, target_offset: int,
                       search_range: int = 0x20000) -> tuple:
    """搜索目标地址附近的 palette。返回 (offset, banks, compression)。"""
    pal_sizes = [96, 64, 32, 128, 160, 192]
    candidates = []
    start = max(0, target_offset - search_range)
    end = min(len(rom), target_offset + search_range)

    for off in range(start, end - 4):
        # 检查 LZ77 压缩的 palette
        if rom[off] == 0x10:
            dst_size = rom[off + 1] | (rom[off + 2] << 8) | (rom[off + 3] << 16)
            if dst_size in pal_sizes:
                for swap in [False, True]:
                    try:
                        dec = lz77_decompress(rom[off:], swap=swap)
                        if dec and len(dec) == dst_size and _is_valid_gba555(dec):
                            comp = "lz77_swap" if swap else "lz77"
                            candidates.append((off, dst_size, comp))
                            break
                    except Exception:
                        continue
        # 检查未压缩的 palette (直接 GBA555 数据)
        elif off + 32 <= end:
            chunk = rom[off:off + 96] if off + 96 <= len(rom) else rom[off:]
            if len(chunk) >= 32 and _is_valid_gba555(chunk):
                # 检查是否像 palette (第一个颜色通常是 0x0000)
                if chunk[0] == 0 and chunk[1] == 0:
                    candidates.append((off, len(chunk) // 2, "none"))

    # 如果附近没找到，搜索整个 ROM (只搜索 LZ77 压缩的 palette)
    if not candidates:
        for off in range(0, len(rom) - 4, 4):  # 4字节对齐加速
            if rom[off] != 0x10:
                continue
            dst_size = rom[off + 1] | (rom[off + 2] << 8) | (rom[off + 3] << 16)
            if dst_size not in pal_sizes:
                continue
            for swap in [False, True]:
                try:
                    dec = lz77_decompress(rom[off:], swap=swap)
                    if dec and len(dec) == dst_size and _is_valid_gba555(dec):
                        comp = "lz77_swap" if swap else "lz77"
                        candidates.append((off, dst_size, comp))
                        break
                except Exception:
                    continue

    if not candidates:
        return None, 0, None

    # 优先级: 96 bytes (3 banks) > 64 > 32 > 其他, 同 size 按距离排序
    def palette_priority(item):
        size = item[1]
        dist = abs(item[0] - target_offset)
        if size == 96:
            return (0, dist)
        elif size == 64:
            return (1, dist)
        elif size == 32:
            return (2, dist)
        else:
            return (3 - size // 100, dist)

    candidates.sort(key=palette_priority)
    best = candidates[0]
    return best[0], best[1] // 32, best[2]


# LZ77 解压缓存: {offset: (decompressed_bytes, swap)}
_lz77_cache: dict = {}


def probe_data(rom: bytes, search_data: bytes) -> list:
    """
    用二进制数据在 ROM 中搜索，返回所有匹配的分析结果。
    支持直接匹配和在 LZ77 解压数据中搜索子串。
    使用缓存避免重复解压。
    """
    matches = []

    # 1. 先尝试直接搜索
    for i in range(len(rom) - len(search_data) + 1):
        if rom[i:i + len(search_data)] == search_data:
            matches.append((i, None, None))  # (offset, decomp_data, sub_offset)

    # 2. 如果直接搜索没找到，在 LZ77 解压数据中搜索
    if not matches and len(search_data) >= 16:
        print("直接搜索未找到，在 LZ77 解压数据中搜索...")
        # 优化: 只扫描对齐的 LZ77 块 (4字节对齐)，且跳过太小的块
        min_dst = len(search_data)
        count = 0
        for off in range(0, len(rom) - 4, 4):  # 4字节对齐
            if rom[off] != 0x10:
                continue
            dst_size = rom[off + 1] | (rom[off + 2] << 8) | (rom[off + 3] << 16)
            if dst_size < min_dst or dst_size > 0x80000:
                continue
            # 尝试解压 (先查缓存)
            for swap in [False, True]:
                cache_key = (off, swap)
                if cache_key in _lz77_cache:
                    dec = _lz77_cache[cache_key]
                else:
                    try:
                        dec = lz77_decompress(rom[off:], swap=swap)
                        if dec and len(dec) == dst_size:
                            _lz77_cache[cache_key] = dec
                        else:
                            dec = None
                    except Exception:
                        dec = None
                if dec and len(dec) == dst_size:
                    # 搜索完整数据
                    sub_idx = dec.find(search_data)
                    if sub_idx >= 0:
                        matches.append((off, dec, sub_idx))
                        count += 1
                        if count >= 3:
                            break
                    else:
                        # 找第一个非零字节作为搜索起点
                        sig_start = 0
                        for k in range(len(search_data)):
                            if search_data[k] != 0:
                                sig_start = k
                                break
                        # 搜索签名部分 (跳过前导零)
                        sig_len = min(256, len(search_data) - sig_start)
                        if sig_len >= 16:
                            sig = search_data[sig_start:sig_start + sig_len]
                            sub_idx = dec.find(sig)
                            if sub_idx >= 0:
                                matches.append((off, dec, sub_idx - sig_start))
                                count += 1
                                if count >= 3:
                                    break
            if count >= 3:
                break
        if count == 0:
            print(f"  (扫描了 {len(range(0, len(rom) - 4, 4))} 个对齐位置)")

    # 3. 分析每个匹配
    results = []
    for match_offset, decomp_data, sub_offset in matches:
        if decomp_data is not None:
            # 在 LZ77 解压数据中找到的匹配
            data_offset = match_offset
            swap = True  # Ruby JP 使用 lz77_swap
            comp_size = find_lz77_size(rom, data_offset)
            decomp_size = len(decomp_data)

            bpp = _detect_bpp(decomp_data)
            w, h, count = _infer_sprite_size(decomp_size, bpp)
            pal_off, pal_banks, pal_comp = _find_palette_near(rom, data_offset)
            ptrs = scan_pointer_sources(rom, data_offset)

            # 如果附近找不到调色板，尝试通过指针表查找
            if pal_off is None and ptrs:
                pal_off, pal_banks, pal_comp = _find_palette_via_pointers(rom, data_offset)

            bank_off, bank_base, bank_list = detect_palette_bank_table(rom, count, pal_banks)

            results.append({
                "match_offset": match_offset,
                "match_in_decomp": sub_offset,
                "data_offset": data_offset,
                "address": offset_to_gba_address(data_offset),
                "compression": "lz77_swap",
                "compressed_size": comp_size,
                "decompressed_size": decomp_size,
                "bpp": bpp,
                "sprite_width": w,
                "sprite_height": h,
                "sprite_count": count,
                "palette_addr": offset_to_gba_address(pal_off) if pal_off else None,
                "palette_banks": pal_banks,
                "palette_compression": pal_comp,
                "pointer_sources": ptrs,
                "bank_table_addr": offset_to_gba_address(bank_off) if bank_off is not None else None,
                "bank_base": bank_base,
                "bank_list": bank_list,
            })
        else:
            # 直接在 ROM 中找到的匹配
            lz77_blocks = _find_lz77_backwards(rom, match_offset)

            if lz77_blocks:
                best = min(lz77_blocks, key=lambda x: abs(x[0] - match_offset))
                data_offset, comp_size, decomp_size, compression = best
                swap = compression == "lz77_swap"
                decomp = lz77_decompress(rom[data_offset:], swap=swap)

                bpp = _detect_bpp(decomp)
                w, h, count = _infer_sprite_size(decomp_size, bpp)
                pal_off, pal_banks, pal_comp = _find_palette_near(rom, data_offset)
                ptrs = scan_pointer_sources(rom, data_offset)

                # 如果附近找不到调色板，尝试通过指针表查找
                if pal_off is None and ptrs:
                    pal_off, pal_banks, pal_comp = _find_palette_via_pointers(rom, data_offset)

                bank_off, bank_base, bank_list = detect_palette_bank_table(rom, count, pal_banks)

                results.append({
                    "match_offset": match_offset,
                    "match_in_decomp": None,
                    "data_offset": data_offset,
                    "address": offset_to_gba_address(data_offset),
                    "compression": compression,
                    "compressed_size": comp_size,
                    "decompressed_size": decomp_size,
                    "bpp": bpp,
                    "sprite_width": w,
                    "sprite_height": h,
                    "sprite_count": count,
                    "palette_addr": offset_to_gba_address(pal_off) if pal_off else None,
                    "palette_banks": pal_banks,
                    "palette_compression": pal_comp,
                    "pointer_sources": ptrs,
                    "bank_table_addr": offset_to_gba_address(bank_off) if bank_off is not None else None,
                    "bank_base": bank_base,
                    "bank_list": bank_list,
                })
            else:
                results.append({
                    "match_offset": match_offset,
                    "match_in_decomp": None,
                    "data_offset": match_offset,
                    "address": offset_to_gba_address(match_offset),
                    "compression": "none",
                    "compressed_size": 0,
                    "decompressed_size": 0,
                    "bpp": 4,
                    "sprite_width": 0,
                    "sprite_height": 0,
                    "sprite_count": 0,
                    "palette_addr": None,
                    "palette_banks": 0,
                    "palette_compression": None,
                    "pointer_sources": [],
                })

    return results


# ─────────────────────────────────────────────
# Export 命令
# ─────────────────────────────────────────────

def _layout_units(layout):
    """把 sprite_layout 按 merge 标志分组成「输出单元」。

    merge: true 表示该段与下一段在游戏里是同一行相邻 sprite，
    导出时横向拼成一张图、导入时按各段宽度裁回。
    """
    units, cur = [], []
    for seg in layout:
        cur.append(seg)
        if not seg.get("merge"):
            units.append(cur)
            cur = []
    if cur:
        units.append(cur)
    return units


def cmd_export(args):
    rom_path = Path(args.rom)

    # --sprite-layout：命令行直接给 JSON（yaml preset 里是原生列表）
    _sl = getattr(args, "sprite_layout", None)
    if isinstance(_sl, str):
        try:
            args.sprite_layout = json.loads(_sl)
        except json.JSONDecodeError as e:
            print(f"错误: --sprite-layout 不是合法 JSON: {e}")
            sys.exit(1)

    if getattr(args, "all", False):
        if args.preset or args.address:
            print("错误: --all 不能与 --preset / address 同时使用")
            sys.exit(1)
        try:
            yaml_path = resolve_game_yaml(rom_path, getattr(args, "config", None))
        except FileNotFoundError as e:
            print(f"错误: {e}")
            sys.exit(1)
        presets = load_tiles_presets(yaml_path)
        # tiles.presets 里可能混着 texts 用的 filter 条目（只有 id/type/value，没有 address），
        # 它们不是图块预设；--all 批量导出必须跳过，否则 apply_tiles_preset_to_args 会 KeyError
        tile_presets = [p for p in presets
                        if p.get("address") or p.get("compose") or p.get("preset")]
        skipped = len(presets) - len(tile_presets)
        if skipped:
            print(f"跳过非图块条目 {skipped} 个："
                  f"{[str(p.get('id')) for p in presets if p not in tile_presets]}")
        presets = tile_presets
        if not presets:
            print(f"错误: {yaml_path} 中 tiles.presets 为空")
            sys.exit(1)
        print(f"导出全部预设 ({len(presets)}) ← {yaml_path.name}")
        from collections import Counter
        addr_count = Counter(str(p.get("address")) for p in presets)
        for p in presets:
            one = argparse.Namespace(**vars(args))
            apply_tiles_preset_to_args(one, p)
            pid = str(p.get("id") or "")
            # 同一地址常有多个 preset（同图块集的不同裁剪窗口）；只按地址命名会互相覆盖，
            # 结果看到的往往是最后一个 preset 的窗口 —— 表现为「导出缺块 / 位置不对」
            one.preset_id = pid if addr_count[str(p.get("address"))] > 1 else None
            print(f"\n=== 预设: {pid} ===")
            _cmd_export_one(one)
        return

    if args.preset:
        try:
            yaml_path = resolve_game_yaml(rom_path, getattr(args, "config", None))
        except FileNotFoundError as e:
            print(f"错误: {e}")
            sys.exit(1)
        p = load_tiles_preset(yaml_path, args.preset)
        apply_tiles_preset_to_args(args, p)
        print(f"预设: {args.preset} ({yaml_path.name})")

    if args.address is None:
        print("错误: 需要 --preset / --all 或 address 参数")
        sys.exit(1)
    _cmd_export_one(args)


def _cmd_export_one(args):
    rom_path = Path(args.rom)
    rom = rom_path.read_bytes()
    addr = _normalize_gba_addr(args.address) if isinstance(args.address, str) else args.address
    offset = gba_address_to_offset(addr)
    bpp = int(args.format.replace("bpp", "")) if "bpp" in args.format else 0

    if args.output:
        output_dir = Path(args.output)
    else:
        output_dir = _get_export_dir(rom_path)
    output_dir.mkdir(parents=True, exist_ok=True)
    meta_dir = output_dir / "meta"
    meta_dir.mkdir(parents=True, exist_ok=True)

    prefix = f"0x{addr:08X}"
    pid_tail = getattr(args, "preset_id", None)
    if pid_tail:
        # 同地址多个 preset 时加 id 后缀，避免输出文件互相覆盖
        prefix = f"{prefix}_{pid_tail}"

    # ── 检测/设置压缩 ──
    compression = args.compression
    if compression == "auto":
        compression = detect_lz77(rom, offset)
        print(f"自动检测压缩: {compression}")
    elif compression == "raw":
        compression = "none"

    # ── 解压 ──
    raw_data = None
    if compression == "lz77" or compression == "lz77_swap":
        swap = compression == "lz77_swap"
        raw_data = lz77_decompress(rom[offset:], swap=swap)
        print(f"解压: {len(raw_data)} bytes")
    elif compression == "none":
        size = int(args.raw_size) if args.raw_size else 0
        if size > 0:
            raw_data = rom[offset:offset + size]
        else:
            raw_data = rom[offset:offset + 0x10000]
            print("警告: 未指定 --raw-size，读取前 64KB")

    if raw_data is None:
        print("错误: 无法读取数据")
        sys.exit(1)

    # ── 加载调色板 ──
    palette_flat = None
    palette_banks = None
    palette_path = None
    if args.palette:
        pal_addr = _normalize_gba_addr(args.palette) if isinstance(args.palette, str) else args.palette
        pal_offset = gba_address_to_offset(pal_addr)
        # 检测 palette 是否压缩
        pal_comp = detect_lz77(rom, pal_offset)
        if pal_comp in ("lz77", "lz77_swap"):
            pal_swap = pal_comp == "lz77_swap"
            pal_data = lz77_decompress(rom[pal_offset:], swap=pal_swap)
            print(f"调色板解压: {len(pal_data)} bytes ({pal_comp})")
        else:
            # raw: 先读大块再自动检测实际大小
            chunk = rom[pal_offset:pal_offset + 512]
            # compose.palette_banks 已显式列了每个 bank 的来源 → 不再自动扩张
            pb_map = (getattr(args, "compose", None) or {}).get("palette_banks")
            pal_sz = (int(args.palette_size) if pb_map
                      else _auto_palette_size(chunk))
            if pal_sz != args.palette_size:
                print(f"调色板大小自动检测: {pal_sz} bytes (原指定 {args.palette_size})")
                args.palette_size = pal_sz
            pal_data = chunk[:pal_sz]
        pal_bank_count = len(pal_data) // 32
        palette_banks = decode_palette_gba555(pal_data, bank_count=pal_bank_count)
        palette_flat = palette_to_rgb_list(pal_data, bank_count=pal_bank_count)
        # 保存调色板可视化
        palette_path = meta_dir / f"{prefix}_palette.png"
        pal_img = render_palette_image(palette_flat)
        pal_img.save(palette_path)
        print(f"调色板: {palette_path}")
    elif bpp in (4, 8):
        print("警告: 未指定调色板 (--palette)，使用默认灰度调色板")
        # 生成默认灰度调色板
        palette_flat = [(i * 17, i * 17, i * 17) for i in range(16)]
        palette_banks = [palette_flat[:16]]

    # ── compose 分支 ──
    compose_info = getattr(args, "compose", None)
    bank_list = None
    if compose_info and palette_flat:
        comp_type = compose_info["type"]
        palette_flat, palette_banks, _pb_count = load_compose_palette_banks(
            rom, compose_info, palette_flat, palette_banks)
        if _pb_count:
            pal_bank_count = _pb_count
        if comp_type == "banner":
            l = compose_info["left"]; r = compose_info["right"]
            left_img = decode_tiles(raw_data[:l["width"] * l["height"] * 64],
                                     bpp, l["width"], l["height"], count=1, palette=palette_flat)[0]
            right_img = decode_tiles(raw_data[l["width"] * l["height"] * 64:
                                              (l["width"] * l["height"] + r["width"] * r["height"]) * 64],
                                      bpp, r["width"], r["height"], count=1, palette=palette_flat)[0]
            composed = Image.new("RGBA", (left_img.width + right_img.width,
                                          max(left_img.height, right_img.height)), (0, 0, 0, 0))
            composed.paste(left_img, (0, 0))
            composed.paste(right_img, (left_img.width, 0))
            sprite_w, sprite_h = composed.width, composed.height
            count = 1
            composed.save(output_dir / f"{prefix}_compose.png")
            print(f"导出 {prefix}_compose.png ({composed.width}×{composed.height})")
        elif comp_type == "logo":
            tm_addr = compose_info["tilemap_address"]
            tm_off = gba_address_to_offset(_normalize_gba_addr(tm_addr)
                                           if isinstance(tm_addr, str) else tm_addr)
            map_data = lz77_decompress(rom[tm_off:], swap=True)
            tw = compose_info["width"]; th = compose_info["height"]
            composed = Image.new("RGBA", (tw * 8, th * 8), (0, 0, 0, 0))
            n = len(raw_data) // 64
            for row in range(th):
                for col in range(tw):
                    idx = map_data[row * tw + col]
                    if idx >= n: continue
                    t = decode_tiles(raw_data[idx * 64:(idx + 1) * 64],
                                     bpp, 1, 1, count=1, palette=palette_flat)[0]
                    composed.paste(t, (col * 8, row * 8))
            composed.save(output_dir / f"{prefix}_compose.png")
            print(f"导出 {prefix}_compose.png ({composed.width}×{composed.height})")
            sprite_w, sprite_h = composed.width, composed.height
            count = 1
        elif comp_type == "bgmap":
            # BG 文本层拼合：tilemap 来自 ROM（LZ 或 raw），每格带自己的 palbank
            tm_addr = compose_info["tilemap_address"]
            tm_off = gba_address_to_offset(_normalize_gba_addr(tm_addr)
                                           if isinstance(tm_addr, str) else tm_addr)
            tm_comp = compose_info.get("tilemap_compression")
            if not tm_comp or tm_comp == "auto":
                tm_comp = detect_lz77(rom, tm_off)
            if tm_comp in ("lz77", "lz77_swap"):
                map_data = lz77_decompress(rom[tm_off:], swap=(tm_comp == "lz77_swap"))
            else:
                map_data = rom[tm_off:tm_off + int(compose_info.get("tilemap_size", 0x800))]

            tw = compose_info["width"]; th = compose_info["height"]
            crop = compose_info.get("crop") or [0, 0, tw * 8, th * 8]
            cx, cy, cw, ch = [int(v) for v in crop]
            entries = list(struct.unpack(f"<{len(map_data) // 2}H",
                                         map_data[:len(map_data) // 2 * 2]))
            # 运行时改写：ROM 的 map 常常是「空白底板」，游戏在进界面时
            # 才把口袋名等字形格写上去（实测背包 BG2：11 格与 ROM 不同）。
            # tilemap_overrides = [[col, row, entry], ...]，只用于拼合，不写回 ROM。
            for ov in compose_info.get("tilemap_overrides") or []:
                col, row, e = int(ov[0]), int(ov[1]), int(ov[2])
                if 0 <= row < th and 0 <= col < tw:
                    entries[row * tw + col] = e
            composed = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
            ts = 64 if bpp == 8 else 32
            n_tiles = len(raw_data) // ts
            flip_lr = Image.Transpose.FLIP_LEFT_RIGHT
            flip_tb = Image.Transpose.FLIP_TOP_BOTTOM
            skipped = 0
            for row in range(th):
                for col in range(tw):
                    e = entries[row * tw + col] if row * tw + col < len(entries) else 0
                    idx = e & 0x3FF
                    bank = (e >> 12) & 0xF
                    if idx >= n_tiles:
                        skipped += 1
                        continue
                    bank_pal = (palette_flat[bank * 16:(bank + 1) * 16]
                                if palette_flat and bank * 16 < len(palette_flat)
                                else (palette_flat or [(0, 0, 0)] * 16)[:16])
                    t = decode_tiles(raw_data[idx * ts:(idx + 1) * ts],
                                     bpp, 1, 1, palette=bank_pal)[0]
                    if e & 0x0400:          # hflip
                        t = t.transpose(flip_lr)
                    if e & 0x0800:          # vflip
                        t = t.transpose(flip_tb)
                    composed.paste(t, (col * 8 - cx, row * 8 - cy))
            composed.save(output_dir / f"{prefix}_compose.png")
            print(f"导出 {prefix}_compose.png ({cw}×{ch}, "
                  f"map {tw}×{th}, 越界 tile {skipped})")
            sprite_w, sprite_h = cw, ch
            count = 1
        elif comp_type == "cells":
            # 运行时拼出来的 BG 层：ROM 里没有对应 tilemap（map 由程序在
            # RAM 里搭），所以直接给「格子表」：[[col, row, entry], ...]。
            # entry 与 GBA BG map 同格式：低 10 位 tile 号、bit10/11 翻转、
            # bit12-15 palbank。只导出/回写 tile 数据，不碰任何 map。
            tw = int(compose_info["width"]); th = int(compose_info["height"])
            crop = compose_info.get("crop") or [0, 0, tw * 8, th * 8]
            cx, cy, cw, ch = [int(v) for v in crop]
            # 精灵可以落在非 8 的整数倍位置（实测领航员菜单行 y=34），
            # 所以 cells 允许带 compose.offset = [dx, dy] 的亚格偏移
            dx, dy = [int(v) for v in (compose_info.get("offset") or [0, 0])]
            cellmap = {}
            for c in compose_info.get("cells") or []:
                src = int(c[3]) if len(c) > 3 else 0
                cellmap[(int(c[0]), int(c[1]))] = (int(c[2]), src)
            # 一条界面可能由多张图块集拼起来（领航员菜单行的最右一格
            # 就来自另一块），所以允许 compose.sources 给出多个源，
            # 每个格子带源号；不给 sources 时沿用 preset 自身地址。
            src_list = compose_info.get("sources")
            if src_list:
                src_data = []
                for s in src_list:
                    soff = gba_address_to_offset(_normalize_gba_addr(s["address"]))
                    scomp = s.get("compression")
                    if scomp in ("lz77", "lz77_swap"):
                        src_data.append(lz77_decompress(
                            rom[soff:], swap=(scomp == "lz77_swap")))
                    else:
                        src_data.append(rom[soff:soff + int(s.get("raw_size") or 0)])
            else:
                src_data = [raw_data]
            composed = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
            ts = 64 if bpp == 8 else 32
            flip_lr = Image.Transpose.FLIP_LEFT_RIGHT
            flip_tb = Image.Transpose.FLIP_TOP_BOTTOM
            skipped = 0
            for (col, row), (e, src) in sorted(cellmap.items()):
                idx = e & 0x3FF
                bank = (e >> 12) & 0xF
                data = src_data[src] if src < len(src_data) else src_data[0]
                n_tiles = len(data) // ts
                if idx >= n_tiles:
                    skipped += 1
                    continue
                bank_pal = (palette_flat[bank * 16:(bank + 1) * 16]
                            if palette_flat and bank * 16 < len(palette_flat)
                            else (palette_flat or [(0, 0, 0)] * 16)[:16])
                t = decode_tiles(data[idx * ts:(idx + 1) * ts],
                                 bpp, 1, 1, palette=bank_pal)[0]
                if e & 0x0400:
                    t = t.transpose(flip_lr)
                if e & 0x0800:
                    t = t.transpose(flip_tb)
                composed.paste(t, (col * 8 + dx - cx, row * 8 + dy - cy))
            composed.save(output_dir / f"{prefix}_compose.png")
            print(f"导出 {prefix}_compose.png ({cw}×{ch}, "
                  f"{len(cellmap)} 格, 越界 tile {skipped})")
            sprite_w, sprite_h = cw, ch
            count = 1
        else:
            print(f"错误: 未知 compose 类型 '{comp_type}'")
            sys.exit(1)
        images = []
    else:
        # ── 标准 sprite 切分 ──
        layout = getattr(args, "sprite_layout", None)
        if layout:
            # ── 混排尺寸：按段解码 ──
            #   merge_group: N  同一段里每 N 个 sprite 横向拼成一张图（同尺寸重复）
            #   merge: true     本段与下一段横向拼成一张图（不同尺寸相邻）
            tile_size = {1: 8, 4: 32, 8: 64}[bpp]
            images = []
            units = _layout_units(layout)

            def _decode_at(off_tiles, tw, th, pal):
                per = tw * th
                start = off_tiles * tile_size
                chunk = raw_data[start:start + per * tile_size]
                if len(chunk) < per * tile_size:
                    print(f"错误: tile_offset={off_tiles} 超出数据范围")
                    sys.exit(1)
                return decode_tiles(chunk, bpp, tw, th, count=1, palette=pal)[0]

            def _hstack(parts):
                canvas = Image.new("RGBA", (sum(p.width for p in parts),
                                            max(p.height for p in parts)),
                                   (0, 0, 0, 0))
                x = 0
                for p in parts:
                    canvas.paste(p, (x, 0))
                    x += p.width
                return canvas

            for unit in units:
                merged = len(unit) > 1
                if merged:
                    parts = []
                    for seg in unit:
                        tw = int(seg["tile_w"]); th = int(seg["tile_h"])
                        if int(seg.get("count", 1)) != 1:
                            print(f"错误: merge 段 {seg} 只能 count=1")
                            sys.exit(1)
                        bank = int(seg.get("bank", 0))
                        pal = (palette_banks[bank]
                               if palette_banks and bank < len(palette_banks)
                               else palette_flat)
                        parts.append(_decode_at(int(seg.get("tile_offset", 0)),
                                                tw, th, pal))
                    images.append(_hstack(parts))
                    continue
                seg = unit[0]
                tw = int(seg["tile_w"]); th = int(seg["tile_h"])
                n = int(seg.get("count", 1))
                off_tiles = int(seg.get("tile_offset", 0))
                bank = int(seg.get("bank", 0))
                pal = (palette_banks[bank]
                       if palette_banks and bank < len(palette_banks)
                       else palette_flat)
                per = tw * th
                mg = max(1, int(seg.get("merge_group", 1) or 1))
                for g0 in range(0, n, mg):
                    grp = [off_tiles + i * per for i in range(g0, min(g0 + mg, n))]
                    parts = [_decode_at(o, tw, th, pal) for o in grp]
                    images.append(parts[0] if len(parts) == 1 else _hstack(parts))
            for i, img in enumerate(images):
                img.save(output_dir / f"{prefix}_{i:02d}.png")
            count = len(images)
            print(f"导出 {count} 张图（{len(layout)} 段 / {len(units)} 组混排）→ {output_dir}")
            sprite_w, sprite_h = images[0].width, images[0].height
            tiles_per_sprite = 0
            bank_list = None
        else:
            # ── 解析 sprite 参数 ──
            sprite_w, sprite_h = [int(x) for x in args.sprite_size.split("x")]
            tile_w, tile_h = sprite_w // 8, sprite_h // 8
            count = int(args.count)
            tiles_per_sprite = tile_w * tile_h

            # ── 可选：按 sprite 指定调色板 bank ──
            bank_list = None
            if args.bank_list:
                bank_list = [int(x) for x in args.bank_list.split(",")]
                if len(bank_list) != count:
                    print(f"警告: --bank-list 长度 {len(bank_list)} != --count {count}")
                    bank_list = (bank_list + [0] * count)[:count]

            # ── 切分 sprite 并保存 ──
            if bank_list and palette_banks:
                images = []
                tile_size = {1: 8, 4: 32, 8: 64}[bpp]
                bytes_per_sprite = tiles_per_sprite * tile_size
                for i in range(count):
                    bank = bank_list[i]
                    if bank >= len(palette_banks):
                        print(f"警告: sprite {i} 指定 bank {bank} 超出可用 bank ({len(palette_banks)})，回退 bank0")
                        bank = 0
                    slice_data = raw_data[i * bytes_per_sprite:(i + 1) * bytes_per_sprite]
                    img = decode_tiles(slice_data, bpp, tile_w, tile_h,
                                       count=1, palette=palette_banks[bank])[0]
                    images.append(img)
            else:
                images = decode_tiles(raw_data, bpp, tile_w, tile_h,
                                      count=count, palette=palette_flat)
            for i, img in enumerate(images):
                png_path = output_dir / f"{prefix}_{i:02d}.png"
                img.save(png_path)

            print(f"导出 {count} 个 sprite → {output_dir}")

    # ── 扫描指针源 ──
    pointer_sources = []
    if args.pointers:
        for ptr_str in args.pointers:
            ptr_addr = _normalize_gba_addr(ptr_str) if isinstance(ptr_str, str) else ptr_str
            ptr_off = gba_address_to_offset(ptr_addr)
            # 读取该指针当前值
            if ptr_off + 4 <= len(rom):
                current_val = struct.unpack("<I", rom[ptr_off:ptr_off + 4])[0]
                pointer_sources.append({
                    "address": f"0x{ptr_addr:08X}",
                    "current_value": f"0x{current_val:08X}",
                    "label": "",
                })
    elif not args.no_scan:
        # 自动扫描
        pointer_sources_addrs = scan_pointer_sources(rom, offset)
        for ptr_addr in pointer_sources_addrs:
            pointer_sources.append({
                "address": f"0x{ptr_addr:08X}",
                "label": "",
            })
        if pointer_sources:
            print(f"自动扫描到 {len(pointer_sources)} 个指针源")

    # ── 生成 meta.json ──
    tiles_per_sprite_val = (sprite_w // 8) * (sprite_h // 8)
    spice_files = [
        {"index": i, "file": f"{prefix}_compose.png"}
        for i in range(count)
    ] if compose_info else [
        {"index": i, "file": f"{prefix}_{i:02d}.png"}
        for i in range(count)
    ]
    meta = {
        "name": args.name or prefix,
        "rom_address": f"0x{addr:08X}",
        "format": args.format,
        "compression": compression,
        "raw_size": len(raw_data),
        "sprite_size_px": [sprite_w, sprite_h],
        "sprite_count": count,
        "tile_size_px": [8, 8],
        "tiles_per_sprite": tiles_per_sprite_val,
        "tile_order": "row_major",
        "palette": {
            "rom_address": f"0x{_normalize_gba_addr(args.palette):08X}" if args.palette else None,
            "format": "gbapal555",
            "bank_count": pal_bank_count,
            "palette_size": args.palette_size,
            "colors_per_bank": 16,
        } if args.palette else None,
        "palette_bank_per_sprite": bank_list if not compose_info else None,
        "use_per_sprite_bank": bool(
            getattr(args, "per_sprite_bank", False) and bank_list and any(bank_list)
            and not compose_info),
        "pointer_sources": pointer_sources,
        "sprites": spice_files,
    }
    if compose_info:
        meta["compose"] = compose_info
    if getattr(args, "sprite_layout", None):
        meta["sprite_layout"] = getattr(args, "sprite_layout")

    meta_path = meta_dir / f"{prefix}_meta.json"
    meta_path.write_text(json.dumps(meta, indent=2, ensure_ascii=False))
    print(f"元数据: {meta_path}")



# ─────────────────────────────────────────────
# Import 命令
# ─────────────────────────────────────────────

def cmd_fix_palette(args):
    """比较 PNG 与 meta 调色板内容，把相似颜色吸附到调色板条目并保存回 PNG。"""
    tiles_dir = Path(args.tiles_dir)
    meta_search_dir = tiles_dir / "meta" if (tiles_dir / "meta").is_dir() else tiles_dir
    meta_files = sorted(meta_search_dir.glob("*_meta.json"))
    if not meta_files:
        print(f"错误: {meta_search_dir} 下未找到 *_meta.json")
        sys.exit(1)

    rom = Path(args.rom).read_bytes()
    threshold = args.threshold
    dry_run = args.dry_run

    print(f"找到 {len(meta_files)} 个元数据文件 (threshold={threshold}, {'dry-run' if dry_run else '就地保存'})\n")

    total_changed = 0
    for meta_path in meta_files:
        meta = json.loads(meta_path.read_text())
        prefix = meta["rom_address"]

        if not (meta.get("palette") and meta["palette"].get("rom_address")):
            print(f"{prefix}: meta 未含调色板，跳过")
            continue
        pal_addr = int(meta["palette"]["rom_address"], 16)
        pal_off = gba_address_to_offset(pal_addr)
        pal_bank_count = meta["palette"].get("bank_count", 3)
        pal_size = meta["palette"].get("palette_size", 96)
        pal_comp = detect_lz77(rom, pal_off)
        if pal_comp in ("lz77", "lz77_swap"):
            pal_data = lz77_decompress(bytes(rom[pal_off:]), swap=(pal_comp == "lz77_swap"))
        else:
            chunk = bytes(rom[pal_off:pal_off + 512])
            pal_sz = _auto_palette_size(chunk)
            if "palette_size" not in meta["palette"]:
                pal_size = pal_sz
            pal_data = bytes(rom[pal_off:pal_off + pal_size])
        palette_flat = palette_to_rgb_list(pal_data, bank_count=pal_bank_count)

        meta_changed = 0
        for sp in meta.get("sprites", []):
            png_file = tiles_dir / sp["file"]
            if not png_file.exists():
                print(f"  {sp['file']}: 不存在，跳过")
                continue
            img = Image.open(png_file).convert("RGBA")
            new_imgs, stats = normalize_images_to_palette([img], palette_flat, threshold)
            if stats["changed"]:
                meta_changed += stats["changed"]
                total_changed += stats["changed"]
                print(f"  {sp['file']}: 调整 {stats['changed']} px")
                for (fr, to), c in stats["remaps"]:
                    print(f"      {fr} -> {to}  x{c}")
                if not dry_run:
                    new_imgs[0].save(png_file)
        print(f"{prefix}: 共 {meta_changed} px" + (" (dry-run，未写入)" if dry_run else ""))
        print()

    print(f"全部完成，共 {total_changed} px 需要调整" + (" (dry-run，未写入)" if dry_run else ""))


def cmd_import(args):
    tiles_dir = Path(args.tiles_dir)
    rom_path = Path(args.rom)
    rom = bytearray(rom_path.read_bytes())
    args.snap_palette = not getattr(args, "no_snap_palette", False)
    output_path = Path(args.output) if args.output else rom_path.with_name(
        rom_path.stem + "_patched" + rom_path.suffix)

    # 扫描所有 meta.json (优先 tiles/meta/，回退 tiles/)
    meta_search_dir = tiles_dir / "meta" if (tiles_dir / "meta").is_dir() else tiles_dir
    meta_files = sorted(meta_search_dir.glob("*_meta.json"))
    if not meta_files:
        print(f"错误: {meta_search_dir} 下未找到 *_meta.json")
        sys.exit(1)

    addr_filter = _normalize_import_addresses(getattr(args, "only", None))
    loaded: list[tuple[Path, dict, int]] = []
    for meta_path in meta_files:
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
        addr = _normalize_gba_addr(meta["rom_address"])
        if addr_filter is not None and addr not in addr_filter:
            continue
        loaded.append((meta_path, meta, addr))
    if addr_filter is not None:
        missing = sorted(addr_filter - {a for _p, _m, a in loaded})
        if missing:
            print(
                "错误: --only 未匹配到 meta: "
                + ", ".join(f"0x{a:08X}" for a in missing)
            )
            sys.exit(1)
        print(
            f"按 --only 导入 {len(loaded)} 项: "
            + ", ".join(f"0x{a:08X}" for _p, _m, a in loaded)
        )
    else:
        print(f"找到 {len(meta_files)} 个元数据文件")

    # 邻接地址：同目录全部 meta（含未导入的），用于原地写入防越界
    neighbor_addrs = sorted(
        {
            _normalize_gba_addr(json.loads(p.read_text(encoding="utf-8"))["rom_address"])
            for p in meta_files
        }
    )
    reloc_base = getattr(args, "reloc_base", None)
    if reloc_base is not None:
        reloc_base = _normalize_gba_addr(reloc_base)

    # ── 可选：缺色写入「新调色板」到指定地址（不改原共享板，防标题背景乱码）──
    new_pal_addr = getattr(args, "new_palette", None)
    palette_override: dict[int, list[tuple]] = {}  # old_pal_gba → flat RGB
    if new_pal_addr:
        new_pal_addr = _normalize_gba_addr(new_pal_addr)
        # 按原 palette 地址分组收集 PNG 色
        by_pal: dict[int, dict] = {}
        for _mp, meta, _addr in loaded:
            pal_info = meta.get("palette") or {}
            if not pal_info.get("rom_address"):
                continue
            old_pal = _normalize_gba_addr(pal_info["rom_address"])
            ent = by_pal.setdefault(old_pal, {
                "meta": meta,
                "colors": set(),
                "used_idx": set(),
            })
            sprite_file = meta.get("sprites", [{}])[0].get(
                "file", f"{meta['rom_address']}_compose.png")
            png_path = tiles_dir / sprite_file
            if png_path.is_file():
                ent["colors"] |= collect_opaque_colors(Image.open(png_path))
            # 原 tile 用过的色号 → 扩展时不占用这些槽
            data_off = gba_address_to_offset(_normalize_gba_addr(meta["rom_address"]))
            kind = detect_lz77(rom, data_off)
            if kind in ("lz77", "lz77_swap"):
                raw_tiles = lz77_decompress(
                    bytes(rom[data_off:]), swap=(kind == "lz77_swap"))
                ent["used_idx"] |= set(raw_tiles)
        for old_pal, ent in by_pal.items():
            meta = ent["meta"]
            pal_info = meta["palette"]
            pal_bank_count = pal_info.get("bank_count", 3)
            pal_size = pal_info.get("palette_size", 96)
            pal_off = gba_address_to_offset(old_pal)
            pal_comp = detect_lz77(rom, pal_off)
            if pal_comp in ("lz77", "lz77_swap"):
                # type_icons 这类只换图、颜色不超出原调色板的资产：压缩调色板
                # 无法原地扩展新色，也不需要 --new-palette；跳过即可，后续
                # 颜色吸附/编码仍用原压缩调色板解出来的颜色。
                print(f"  跳过压缩调色板 0x{old_pal:08X} 的 --new-palette 扩展"
                      f"（{pal_comp}；颜色未超出原板）")
                continue
            if "palette_size" not in pal_info:
                pal_size = _auto_palette_size(bytes(rom[pal_off:pal_off + 512]))
            pal_data = bytes(rom[pal_off:pal_off + pal_size])
            flat = palette_to_rgb_list(pal_data, bank_count=pal_bank_count)
            have = {rgb_to_gba555_tuple(c) for c in flat}
            missing = sorted(ent["colors"] - have)
            try:
                new_bytes, n_added = extend_palette_bytes(
                    pal_data,
                    missing,
                    bank_count=pal_bank_count,
                    used_color_indices=ent["used_idx"],
                )
            except ValueError as e:
                print(f"错误: --new-palette 扩展失败: {e}")
                sys.exit(1)
            dst_off = gba_address_to_offset(new_pal_addr)
            if dst_off % 4:
                dst_off = _align_up(dst_off, 4)
                new_pal_addr = offset_to_gba_address(dst_off)
            need_end = dst_off + len(new_bytes)
            if need_end > len(rom):
                rom.extend(b"\x00" * (need_end - len(rom)))
            # 拒绝踩到本批图块原址
            for _p, _m, a in loaded:
                a0 = gba_address_to_offset(a)
                if a0 < need_end and a0 + 4 > dst_off:
                    print(
                        f"错误: 新调色板 0x{new_pal_addr:08X} 与图块 "
                        f"0x{a:08X} 重叠"
                    )
                    sys.exit(1)
            rom[dst_off:dst_off + len(new_bytes)] = new_bytes
            n_ptr = patch_pointers_to_target(
                rom, old_pal, new_pal_addr, label="(palette)")
            print(
                f"新调色板: 0x{old_pal:08X} → 0x{new_pal_addr:08X} "
                f"({len(new_bytes)} B, +{n_added} 色, {n_ptr} 指针)"
            )
            if n_ptr == 0:
                print("警告: 未找到指向原调色板的指针，游戏可能仍读旧板")
            palette_override[old_pal] = palette_to_rgb_list(
                new_bytes, bank_count=pal_bank_count)
            # 多板共用同一 --new-palette 地址时只写一次
            break
        # 有新板时禁止吸附到旧色（缺色已进新板）
        args.snap_palette = False

    for meta_path, meta, addr in loaded:
        prefix = meta["rom_address"]
        offset = gba_address_to_offset(addr)
        bpp = int(meta["format"].replace("bpp", "")) if "bpp" in meta["format"] else 0
        sprite_w, sprite_h = meta["sprite_size_px"]
        count = meta["sprite_count"]
        tile_w, tile_h = sprite_w // 8, sprite_h // 8

        print(f"\n处理 {prefix} ({meta['format']}, {count} sprites)")

        # ── 加载调色板 ──
        palette_flat = None
        palette_banks = None
        if meta.get("palette") and meta["palette"].get("rom_address"):
            pal_addr = _normalize_gba_addr(meta["palette"]["rom_address"])
            if pal_addr in palette_override:
                palette_flat = palette_override[pal_addr]
                print(f"  使用新调色板 ({len(palette_flat)} 色)")
            else:
                pal_offset = gba_address_to_offset(pal_addr)
                pal_comp = detect_lz77(rom, pal_offset)
                pal_bank_count = meta["palette"].get("bank_count", 3)
                pal_size = meta["palette"].get("palette_size", 96)
                if pal_comp in ("lz77", "lz77_swap"):
                    pal_swap = pal_comp == "lz77_swap"
                    pal_data = lz77_decompress(bytes(rom[pal_offset:]), swap=pal_swap)
                else:
                    chunk = bytes(rom[pal_offset:pal_offset + 512])
                    pal_sz = _auto_palette_size(chunk)
                    if "palette_size" not in meta["palette"]:
                        pal_size = pal_sz
                        print(f"  调色板自动检测: {pal_size} bytes")
                    pal_data = bytes(rom[pal_offset:pal_offset + pal_size])
                palette_flat = palette_to_rgb_list(pal_data, bank_count=pal_bank_count)
                palette_banks = decode_palette_gba555(pal_data, bank_count=pal_bank_count)

        # ── 读取所有 sprite ──
        all_raw = bytearray()
        compose_meta = meta.get("compose")
        palette_flat, palette_banks, _pb_count = load_compose_palette_banks(
            rom, compose_meta, palette_flat, palette_banks)
        if compose_meta and palette_flat:
            comp_type = compose_meta["type"]
            # 从 meta 中读取实际文件名，兼容旧的硬编码名称
            sprite_file = meta.get("sprites", [{}])[0].get("file", f"{prefix}_compose.png")
            png_file = tiles_dir / sprite_file
            if not png_file.exists():
                print(f"错误: 找不到 {png_file}")
                sys.exit(1)
            img = Image.open(png_file).convert("RGBA")
            if args.snap_palette:
                img, snap_stats = normalize_images_to_palette(
                    [img], palette_flat, args.palette_threshold)
                img = img[0]
                if snap_stats["changed"]:
                    print(f"  {png_file.name}: 颜色吸附 {snap_stats['changed']} px:")
                    for (fr, to), c in snap_stats["remaps"]:
                        print(f"      {fr} -> {to}  x{c}")
            if comp_type == "banner":
                l = compose_meta["left"]; r = compose_meta["right"]
                lw_px = l["width"] * 8; lh_px = l["height"] * 8
                rw_px = r["width"] * 8; rh_px = r["height"] * 8
                left_img = img.crop((0, 0, lw_px, lh_px))
                right_img = img.crop((lw_px, 0, lw_px + rw_px, rh_px))
                all_raw.extend(encode_tiles_8bpp_from_raw(
                    [left_img], l["width"], l["height"], palette_flat))
                all_raw.extend(encode_tiles_8bpp_from_raw(
                    [right_img], r["width"], r["height"], palette_flat))
            elif comp_type == "logo":
                # 原算法：按 tilemap 逐格 scatter 写 tile 表，不改 map
                tm_addr = compose_meta["tilemap_address"]
                tm_off = gba_address_to_offset(
                    _normalize_gba_addr(tm_addr) if isinstance(tm_addr, str) else tm_addr)
                map_data = lz77_decompress(rom[tm_off:], swap=True)
                tw = compose_meta["width"]; th = compose_meta["height"]
                if img.size != (tw * 8, th * 8):
                    print(f"错误: 图片尺寸 {img.size} ≠ 期望 {tw*8}×{th*8}, 图片可能被编辑过")
                    sys.exit(1)
                orig_tiles = lz77_decompress(rom[offset:], swap=True)
                new_tiles = bytearray(orig_tiles)
                ts = 64; n = len(orig_tiles) // ts
                for row in range(th):
                    for col in range(tw):
                        idx = map_data[row * tw + col]
                        if idx >= n: continue
                        px = col * 8; py = row * 8
                        tile_img = img.crop((px, py, px + 8, py + 8))
                        td = encode_tiles_8bpp_from_raw([tile_img], 1, 1, palette_flat)
                        new_tiles[idx * ts:(idx + 1) * ts] = td
                all_raw = new_tiles
            elif comp_type == "bgmap":
                # 与 logo 相反：BG 层可能有多个 palbank / 翻转，逐格按原 entry 写回。
                # 只改 tile 数据，tilemap 原样保留（“不改 map / 不重映射”）。
                tm_addr = compose_meta["tilemap_address"]
                tm_off = gba_address_to_offset(
                    _normalize_gba_addr(tm_addr) if isinstance(tm_addr, str) else tm_addr)
                tm_comp = compose_meta.get("tilemap_compression")
                if not tm_comp or tm_comp == "auto":
                    tm_comp = detect_lz77(rom, tm_off)
                if tm_comp in ("lz77", "lz77_swap"):
                    map_data = lz77_decompress(rom[tm_off:], swap=(tm_comp == "lz77_swap"))
                else:
                    map_data = rom[tm_off:tm_off + int(compose_meta.get("tilemap_size", 0x800))]
                tw = compose_meta["width"]; th = compose_meta["height"]
                crop = compose_meta.get("crop") or [0, 0, tw * 8, th * 8]
                cx, cy, cw, ch = [int(v) for v in crop]
                if img.size != (cw, ch):
                    print(f"错误: 图片尺寸 {img.size} ≠ 期望 {cw}×{ch}（preset 的 crop 变了？）")
                    sys.exit(1)
                entries = list(struct.unpack(f"<{len(map_data) // 2}H",
                                             map_data[:len(map_data) // 2 * 2]))
                for ov in compose_meta.get("tilemap_overrides") or []:
                    col, row, e = int(ov[0]), int(ov[1]), int(ov[2])
                    if 0 <= row < th and 0 <= col < tw:
                        entries[row * tw + col] = e
                if meta["compression"] in ("lz77", "lz77_swap"):
                    orig_tiles = lz77_decompress(
                        rom[offset:], swap=(meta["compression"] == "lz77_swap"))
                else:
                    orig_tiles = rom[offset:offset + meta.get("raw_size", 0)]
                new_tiles = bytearray(orig_tiles)
                ts = 64 if bpp == 8 else 32
                n = len(orig_tiles) // ts
                flip_lr = Image.Transpose.FLIP_LEFT_RIGHT
                flip_tb = Image.Transpose.FLIP_TOP_BOTTOM
                written = 0
                for row in range(th):
                    for col in range(tw):
                        i = row * tw + col
                        if i >= len(entries):
                            continue
                        e = entries[i]
                        idx = e & 0x3FF
                        bank = (e >> 12) & 0xF
                        if idx >= n:
                            continue
                        px = col * 8 - cx
                        py = row * 8 - cy
                        if px < 0 or py < 0 or px + 8 > cw or py + 8 > ch:
                            continue
                        tile_img = img.crop((px, py, px + 8, py + 8))
                        if e & 0x0400:        # hflip：图片是屏幕方向，先翻回 tile 方向
                            tile_img = tile_img.transpose(flip_lr)
                        if e & 0x0800:
                            tile_img = tile_img.transpose(flip_tb)
                        bank_pal = (palette_flat[bank * 16:(bank + 1) * 16]
                                    if palette_flat and bank * 16 < len(palette_flat)
                                    else (palette_flat or [(0, 0, 0)] * 16)[:16])
                        if bpp == 8:
                            td = encode_tiles_8bpp_from_raw([tile_img], 1, 1, bank_pal)
                        else:
                            td = encode_tiles_4bpp_from_raw([tile_img], 1, 1, bank_pal)
                        new_tiles[idx * ts:(idx + 1) * ts] = td
                        written += 1
                all_raw = new_tiles
                print(f"  bgmap 写回 {written} 格 / {len(orig_tiles)}B")
            elif comp_type == "cells":
                # 与 bgmap 同样只改 tile 数据；map 来自 preset 的显式格子表
                tw = int(compose_meta["width"]); th = int(compose_meta["height"])
                crop = compose_meta.get("crop") or [0, 0, tw * 8, th * 8]
                cx, cy, cw, ch = [int(v) for v in crop]
                if img.size != (cw, ch):
                    print(f"错误: 图片尺寸 {img.size} ≠ 期望 {cw}×{ch}（preset 的 crop 变了？）")
                    sys.exit(1)
                dx, dy = [int(v) for v in (compose_meta.get("offset") or [0, 0])]
                cellmap = {}
                for c in compose_meta.get("cells") or []:
                    src = int(c[3]) if len(c) > 3 else 0
                    cellmap[(int(c[0]), int(c[1]))] = (int(c[2]), src)

                # ── tiles.config.json：按 meta 地址覆盖指定格的 tile 号/来源 ──
                # 用于原图 tile 池复用的界面（两个格子共用同一 tile）：
                # 给其中一格换到空闲 tile 号，避免两个不同汉字互相覆盖。
                tc_path = tiles_dir / "tiles.config.json"
                if tc_path.is_file():
                    tc = json.loads(tc_path.read_text(encoding="utf-8"))
                    for ov in tc.get("cells", []):
                        if _normalize_gba_addr(ov.get("address")) != addr:
                            continue
                        key = (int(ov["x"]), int(ov["y"]))
                        if key not in cellmap:
                            continue
                        old_e, old_src = cellmap[key]
                        tile = (int(str(ov["tile"]), 16)
                                if isinstance(ov["tile"], str) else int(ov["tile"]))
                        cellmap[key] = ((old_e & ~0x3FF) | (tile & 0x3FF),
                                        int(ov.get("src", old_src)))
                        print(f"  tiles.config 覆盖格 ({key[0]},{key[1]}) "
                              f"tile=0x{tile:X} src={int(ov.get('src', old_src))}")

                # ── 多图块集：一条界面由几块拼成时，逐块就地打补丁 ──
                # 只做原地写回（不搬迁、不改指针）：翻译只是换同尺寸的图，
                # 压缩后体积通常不超过原槽位。
                src_list = compose_meta.get("sources")
                if src_list:
                    ts = 64 if bpp == 8 else 32
                    flip_lr = Image.Transpose.FLIP_LEFT_RIGHT
                    flip_tb = Image.Transpose.FLIP_TOP_BOTTOM
                    for si, s in enumerate(src_list):
                        s_off = gba_address_to_offset(
                            _normalize_gba_addr(s["address"]))
                        scomp = s.get("compression")
                        if scomp in ("lz77", "lz77_swap"):
                            orig = lz77_decompress(
                                bytes(rom[s_off:]),
                                swap=(scomp == "lz77_swap"))
                        else:
                            orig = bytes(rom[s_off:s_off + int(s.get("raw_size") or 0)])
                        new_s = bytearray(orig)
                        n = len(orig) // ts
                        cnt = 0
                        for (col, row), (e, src) in sorted(cellmap.items()):
                            if src != si:
                                continue
                            idx = e & 0x3FF
                            bank = (e >> 12) & 0xF
                            if idx >= n:
                                continue
                            px = col * 8 + dx - cx
                            py = row * 8 + dy - cy
                            if px < 0 or py < 0 or px + 8 > cw or py + 8 > ch:
                                continue
                            tile_img = img.crop((px, py, px + 8, py + 8))
                            if e & 0x0400:
                                tile_img = tile_img.transpose(flip_lr)
                            if e & 0x0800:
                                tile_img = tile_img.transpose(flip_tb)
                            bank_pal = (palette_flat[bank * 16:(bank + 1) * 16]
                                        if palette_flat and bank * 16 < len(palette_flat)
                                        else (palette_flat or [(0, 0, 0)] * 16)[:16])
                            if bpp == 8:
                                td = encode_tiles_8bpp_from_raw(
                                    [tile_img], 1, 1, bank_pal)
                            else:
                                td = encode_tiles_4bpp_from_raw(
                                    [tile_img], 1, 1, bank_pal)
                            new_s[idx * ts:(idx + 1) * ts] = td
                            cnt += 1
                        if cnt == 0:
                            continue
                        if scomp in ("lz77", "lz77_swap"):
                            comp = lz77_compress(bytes(new_s),
                                                 swap=(scomp == "lz77_swap"))
                            cap = find_lz77_size(bytes(rom), s_off)
                            if len(comp) > cap:
                                # 与标准 sprite 分支同一套重定位机制：
                                # 写入空闲区（reloc_base 起）并改所有指向 source 的指针。
                                ptr_addrs = s.get("pointer_sources")
                                if ptr_addrs:
                                    ptr_addrs = [
                                        int(p["address"], 16) if isinstance(p, dict)
                                        else int(p, 16)
                                        for p in ptr_addrs
                                    ]
                                else:
                                    ptr_addrs = scan_pointer_sources(bytes(rom), s_off)
                                free_start = (reloc_base if reloc_base is not None
                                              else 0x09200000)
                                free_addr = find_free_space(
                                    rom, len(comp), start=free_start, align=4)
                                if free_addr < 0:
                                    print("错误: 未找到足够空闲空间")
                                    sys.exit(1)
                                free_offset = gba_address_to_offset(free_addr)
                                if free_offset % 4 != 0:
                                    free_offset = _align_up(free_offset, 4)
                                    free_addr = offset_to_gba_address(free_offset)
                                need_end = free_offset + len(comp)
                                if need_end > len(rom):
                                    rom.extend(b"\x00" * (need_end - len(rom)))
                                rom[free_offset:free_offset + len(comp)] = comp
                                for ptr_addr in ptr_addrs:
                                    patch_pointer(rom, gba_address_to_offset(ptr_addr),
                                                  free_addr)
                                print(f"  source {s['address']} 超槽位 {cap}B → "
                                      f"重定位 0x{free_addr:08X}"
                                      f"（改 {len(ptr_addrs)} 指针）")
                                continue
                            rom[s_off:s_off + len(comp)] = comp
                        else:
                            if len(new_s) != len(orig):
                                print("错误: raw source 尺寸变化")
                                sys.exit(1)
                            rom[s_off:s_off + len(new_s)] = new_s
                        print(f"  source{si} {s['address']}: 写回 {cnt} 格 / {len(orig)}B")
                    continue

                if meta["compression"] in ("lz77", "lz77_swap"):
                    orig_tiles = lz77_decompress(
                        rom[offset:], swap=(meta["compression"] == "lz77_swap"))
                else:
                    orig_tiles = rom[offset:offset + meta.get("raw_size", 0)]
                new_tiles = bytearray(orig_tiles)
                ts = 64 if bpp == 8 else 32
                n = len(orig_tiles) // ts
                flip_lr = Image.Transpose.FLIP_LEFT_RIGHT
                flip_tb = Image.Transpose.FLIP_TOP_BOTTOM
                written = 0
                for (col, row), (e, _src) in sorted(cellmap.items()):
                    idx = e & 0x3FF
                    bank = (e >> 12) & 0xF
                    if idx >= n:
                        continue
                    px = col * 8 + dx - cx
                    py = row * 8 + dy - cy
                    if px < 0 or py < 0 or px + 8 > cw or py + 8 > ch:
                        continue
                    tile_img = img.crop((px, py, px + 8, py + 8))
                    if e & 0x0400:
                        tile_img = tile_img.transpose(flip_lr)
                    if e & 0x0800:
                        tile_img = tile_img.transpose(flip_tb)
                    bank_pal = (palette_flat[bank * 16:(bank + 1) * 16]
                                if palette_flat and bank * 16 < len(palette_flat)
                                else (palette_flat or [(0, 0, 0)] * 16)[:16])
                    if bpp == 8:
                        td = encode_tiles_8bpp_from_raw([tile_img], 1, 1, bank_pal)
                    else:
                        td = encode_tiles_4bpp_from_raw([tile_img], 1, 1, bank_pal)
                    new_tiles[idx * ts:(idx + 1) * ts] = td
                    written += 1
                all_raw = new_tiles
                print(f"  cells 写回 {written} 格 / {len(orig_tiles)}B")
            else:
                print(f"错误: 未知 compose 类型 '{comp_type}'")
                sys.exit(1)
            print(f"compose 分解: {len(all_raw)} bytes")
        else:
            layout = meta.get("sprite_layout")
            if layout:
                # ── 混排尺寸：按段编码；merge 段从一张图按宽度裁回各段 ──
                all_raw = bytearray()
                idx = 0
                units = _layout_units(layout)

                def _pal_slice(bank):
                    return (palette_flat[bank * 16:(bank + 1) * 16]
                            if palette_flat and len(palette_flat) >= (bank + 1) * 16
                            else palette_flat or [])

                for unit in units:
                    if len(unit) == 1:
                        seg = unit[0]
                        tw = int(seg["tile_w"]); th = int(seg["tile_h"])
                        n = int(seg.get("count", 1))
                        mg = max(1, int(seg.get("merge_group", 1) or 1))
                        pal_slice = _pal_slice(int(seg.get("bank", 0)))
                        for g0 in range(0, n, mg):
                            png_file = tiles_dir / f"{prefix}_{idx:02d}.png"
                            if not png_file.exists():
                                print(f"错误: 找不到 {png_file}")
                                sys.exit(1)
                            img = Image.open(png_file).convert("RGBA")
                            grp = list(range(g0, min(g0 + mg, n)))
                            if len(grp) == 1:
                                parts = [img]
                            else:
                                if img.width < tw * 8 * len(grp) or img.height < th * 8:
                                    print(f"错误: {png_file.name} 尺寸 {img.size} "
                                          f"放不下 {len(grp)} 个 {tw * 8}x{th * 8}")
                                    sys.exit(1)
                                parts = [img.crop((k * tw * 8, 0,
                                                   (k + 1) * tw * 8, th * 8))
                                         for k in range(len(grp))]
                            for part in parts:
                                if bpp == 8:
                                    all_raw.extend(encode_tiles_8bpp_from_raw(
                                        [part], tw, th, pal_slice))
                                else:
                                    all_raw.extend(encode_tiles_4bpp_from_raw(
                                        [part], tw, th, pal_slice))
                            idx += 1
                    else:
                        png_file = tiles_dir / f"{prefix}_{idx:02d}.png"
                        if not png_file.exists():
                            print(f"错误: 找不到 {png_file}")
                            sys.exit(1)
                        img = Image.open(png_file).convert("RGBA")
                        x = 0
                        for seg in unit:
                            tw = int(seg["tile_w"]); th = int(seg["tile_h"])
                            w_px, h_px = tw * 8, th * 8
                            if x + w_px > img.width or h_px > img.height:
                                print(f"错误: {png_file.name} 尺寸 {img.size} 放不下 "
                                      f"merge 段 {seg}")
                                sys.exit(1)
                            part = img.crop((x, 0, x + w_px, h_px))
                            pal_slice = _pal_slice(int(seg.get("bank", 0)))
                            if bpp == 8:
                                all_raw.extend(encode_tiles_8bpp_from_raw(
                                    [part], tw, th, pal_slice))
                            else:
                                all_raw.extend(encode_tiles_4bpp_from_raw(
                                    [part], tw, th, pal_slice))
                            x += w_px
                        idx += 1
                print(f"混排导入 {idx} 张图（{len(layout)} 段 / {len(units)} 组）")
            for i in ([] if layout else range(count)):
                # 优先读 .raw，没有则读 .png
                raw_file = tiles_dir / f"{prefix}_{i:02d}.raw"
                png_file = tiles_dir / f"{prefix}_{i:02d}.png"

                if raw_file.exists():
                    sprite_data = raw_file.read_bytes()
                    all_raw.extend(sprite_data)
                elif png_file.exists():
                    img = Image.open(png_file).convert("RGBA")
                    if bpp == 8:
                        if args.snap_palette and palette_flat:
                            img, snap_stats = normalize_images_to_palette(
                                [img], palette_flat, args.palette_threshold)
                            img = img[0]
                            if snap_stats["changed"]:
                                print(f"  {png_file.name}: 颜色吸附 {snap_stats['changed']} px:")
                                for (fr, to), c in snap_stats["remaps"]:
                                    print(f"      {fr} -> {to}  x{c}")
                        sprite_data = encode_tiles_8bpp_from_raw(
                            [img], tile_w, tile_h, palette_flat or [])
                    elif bpp == 4:
                        use_bank = bool(meta.get("use_per_sprite_bank"))
                        sbanks = meta.get("palette_bank_per_sprite") or []
                        bank = sbanks[i] if (use_bank and i < len(sbanks)) else 0
                        if use_bank and len(palette_flat) >= (bank + 1) * 16:
                            pal_slice = palette_flat[bank * 16:(bank + 1) * 16]
                        else:
                            pal_slice = palette_flat or []
                        if args.snap_palette and pal_slice:
                            img, snap_stats = normalize_images_to_palette(
                                [img], pal_slice, args.palette_threshold)
                            img = img[0]
                            if snap_stats["changed"]:
                                print(f"  {png_file.name}: 颜色吸附 {snap_stats['changed']} px:")
                                for (fr, to), c in snap_stats["remaps"]:
                                    print(f"      {fr} -> {to}  x{c}")
                        sprite_data = encode_tiles_4bpp_from_raw(
                            [img], tile_w, tile_h, pal_slice)
                    else:
                        sprite_data = encode_tiles_4bpp([img], tile_w, tile_h)
                    all_raw.extend(sprite_data)
                else:
                    print(f"警告: 找不到 {prefix}_{i:02d}.raw 或 .png，跳过")
                    continue
        # 标准导入：如果没有读到任何一个 sprite，中止
        if not compose_meta and len(all_raw) < meta.get("raw_size", 1):
            print(f"错误: {prefix} 未读取到任何 sprite 数据 (期望 {meta['raw_size']} bytes, 实际 {len(all_raw)} bytes)。请重新 export 后重试。")
            sys.exit(1)


        print(f"读取 {count} 个 sprite，共 {len(all_raw)} bytes")

        # ── LZ77 压缩 ──
        compression = meta["compression"]
        if compression == "lz77" or compression == "lz77_swap":
            swap = compression == "lz77_swap"
            compressed = lz77_compress(bytes(all_raw), swap=swap)
            print(f"压缩: {len(all_raw)} → {len(compressed)} bytes")
        elif compression == "none":
            compressed = bytes(all_raw)
        else:
            print(f"错误: 未知压缩格式 '{compression}'")
            sys.exit(1)

        # ── 检查原数据大小（并钳到下一图块地址，防踩标题横幅等）──
        if rom[offset] == 0x10:
            original_compressed_size = find_lz77_size(rom, offset)
        else:
            original_compressed_size = meta["raw_size"]
        slot_cap = _inplace_slot_bytes(addr, original_compressed_size, neighbor_addrs)
        if slot_cap < original_compressed_size:
            print(
                f"  原地槽钳制: LZ={original_compressed_size} → {slot_cap} "
                f"(下一地址防重叠)"
            )
            original_compressed_size = slot_cap

        # ── 写入新数据 ──
        if len(compressed) <= original_compressed_size:
            # 新数据比原来小（或相同），原地写入
            write_offset = offset
            # ★ 2026-11-05 修正：尾部**不能补 0x00**。
            #
            # 旧行为：`rom[end:] = b"\x00" * remaining`。
            # 实测后果（bag 场景左侧背包图变成竖条）：
            #   `0x0836D268` 的标题 LOGO 新数据只有 4,464B，原版 6,658B，
            #   中间 2,194B 被清零。但这段在原版里并**不是**填充 ——
            #   其中 2,070B 是紧邻的背包图集数据（两个图块之间没有空隙，
            #   `_inplace_slot_bytes` 的注释也写明「标题 Logo 与横幅原盘
            #   仅隔 2B」）。清零 = 直接抹掉别的图形 ⇒ 画面上出现竖条。
            #
            # 正确做法：保留原字节。压缩流自带长度头（0x10 <size24>），
            # 解码器读到声明长度就停，后面的旧字节不会被当成这张图的数据；
            # 而它们对**别的**图仍然有效。这样既不多占空间，也不破坏邻居。
            rom[write_offset:write_offset + len(compressed)] = compressed
            print(f"原地写入: offset=0x{write_offset:08X}"
                  f"（尾部 {original_compressed_size - len(compressed)}B 保留原字节）")

            # ── 恢复指针到原地址 ──
            # 若此前曾因数据放不下被搬迁过，指针还指向搬迁位置 (游戏读不到 ->
            # 图标乱码/崩溃)。数据已回原位，必须把指针改回原地址。
            for ptr_info in meta.get("pointer_sources", []):
                ptr_addr = int(ptr_info["address"], 16)
                ptr_off = gba_address_to_offset(ptr_addr)
                orig_val = int(ptr_info.get("current_value", hex(addr)), 16)
                if int.from_bytes(rom[ptr_off:ptr_off + 4], "little") != orig_val:
                    patch_pointer(rom, ptr_off, orig_val)
                    print(f"  指针恢复: 0x{ptr_addr:08X} → 0x{orig_val:08X}")
        else:
            # 新数据更大，需要找空闲区（4 字节对齐；未对齐会花屏）
            free_start = reloc_base if reloc_base is not None else 0x09200000
            free_addr = find_free_space(rom, len(compressed), start=free_start, align=4)
            if free_addr < 0:
                print("错误: 未找到足够空闲空间")
                sys.exit(1)
            free_offset = gba_address_to_offset(free_addr)
            if free_offset % 4 != 0:
                free_offset = _align_up(free_offset, 4)
                free_addr = offset_to_gba_address(free_offset)
            # 扩展 ROM 以容纳新数据
            needed_end = free_offset + len(compressed)
            if needed_end > len(rom):
                rom.extend(b"\x00" * (needed_end - len(rom)))
            rom[free_offset:free_offset + len(compressed)] = compressed
            write_offset = free_offset
            print(
                f"新数据写入空闲区: 0x{free_addr:08X} "
                f"({len(compressed)} bytes, align4)"
            )

            # ── 更新所有指针 ──
            for ptr_info in meta.get("pointer_sources", []):
                ptr_addr = int(ptr_info["address"], 16)
                ptr_off = gba_address_to_offset(ptr_addr)
                patch_pointer(rom, ptr_off, free_addr)
                print(f"  指针更新: 0x{ptr_addr:08X} → 0x{free_addr:08X}")

        # ── 写入后自校验: 解压写入的数据，确认与源数据一致 ──
        if compression in ("lz77", "lz77_swap"):
            try:
                written_raw = lz77_decompress(
                    bytes(rom[write_offset:write_offset + len(compressed)]), swap=swap)
                if written_raw != bytes(all_raw):
                    print(f"错误: 0x{prefix} 写入后解压与源数据不一致！")
                    sys.exit(1)
                print(f"自校验通过: 0x{write_offset:08X} 处 {len(written_raw)} bytes 可正确还原")
            except Exception as e:
                print(f"错误: 0x{prefix} 写入后自校验失败: {e}")
                sys.exit(1)

    # ── tiles.config.json：直接覆盖 ROM 中的 16/32 位值（如 tilemap entry）──
    tc_path = tiles_dir / "tiles.config.json"
    if tc_path.is_file():
        tc = json.loads(tc_path.read_text(encoding="utf-8"))
        for ov in tc.get("words", []):
            wa = _normalize_gba_addr(ov["address"])
            woff = gba_address_to_offset(wa)
            val = int(str(ov["value"]), 16) if isinstance(ov["value"], str) else int(ov["value"])
            size = int(ov.get("size", 4))
            rom[woff:woff + size] = val.to_bytes(size, "little")
            print(f"  覆盖 ROM 0x{wa:08X} [{size}B] = 0x{val:0{size * 2}X}")

    # ── 保存 ──
    output_path.write_bytes(rom)
    print(f"\n输出: {output_path} ({len(rom)} bytes)")


# ─────────────────────────────────────────────
# Probe 命令
# ─────────────────────────────────────────────

def cmd_probe(args):
    rom_path = Path(args.rom)
    rom = rom_path.read_bytes()

    # 读取搜索数据: --bin, --hex, 或 --hex-file
    if args.bin:
        bin_path = Path(args.bin)
        if not bin_path.exists():
            print(f"错误: 文件不存在 {bin_path}")
            sys.exit(1)
        search_data = bin_path.read_bytes()
        print(f"搜索 bin: {bin_path.name} ({len(search_data)} bytes)")
    elif args.hex:
        search_data = _parse_hex_string(args.hex)
        print(f"搜索 hex: {args.hex[:40]}{'...' if len(args.hex) > 40 else ''}")
    elif args.hex_file:
        hex_file = Path(args.hex_file)
        if not hex_file.exists():
            print(f"错误: 文件不存在 {hex_file}")
            sys.exit(1)
        hex_str = hex_file.read_text().replace("\n", "").replace("\r", "").replace(" ", "")
        search_data = _parse_hex_string(hex_str)
        print(f"搜索 hex-file: {hex_file.name} ({len(search_data)} bytes)")
    else:
        print("错误: 需要 --bin, --hex, 或 --hex-file 参数")
        sys.exit(1)

    print(f"ROM 大小: {len(rom)} bytes\n")

    results = probe_data(rom, search_data)

    if not results:
        print("未找到匹配!")
        sys.exit(1)

    print(f"找到 {len(results)} 个匹配\n")

    for i, result in enumerate(results):
        match_offset = result["match_offset"]
        data_offset = result["data_offset"]
        compression = result["compression"]
        comp_size = result["compressed_size"]
        decomp_size = result["decompressed_size"]
        bpp = result["bpp"]
        w = result["sprite_width"]
        h = result["sprite_height"]
        count = result["sprite_count"]
        pal_off = result["palette_addr"]
        pal_banks = result["palette_banks"]
        pal_comp = result["palette_compression"]
        ptrs = result["pointer_sources"]
        match_in_decomp = result.get("match_in_decomp")
        bank_table_addr = result.get("bank_table_addr")
        bank_list = result.get("bank_list")
        bank_base = result.get("bank_base")

        # 使用手动指定的调色板覆盖自动检测结果
        if args.palette:
            pal_off = _normalize_gba_addr(args.palette)
            pal_banks = 3
            pal_comp = "manual"

        print(f"{'=' * 50}")
        print(f"[{i + 1}] 文件偏移: 0x{match_offset:06X}")
        print(f"{'=' * 50}")
        print(f"数据位置: 0x{data_offset:06X} (GBA 0x{offset_to_gba_address(data_offset):08X})")
        if match_in_decomp is not None:
            print(f"匹配位置: 解压数据偏移 +0x{match_in_decomp:X}")
        print(f"压缩: {compression} ({comp_size} → {decomp_size} bytes)")
        print(f"格式: {bpp}bpp")
        print(f"Sprite: {w}x{h} × {count}")
        if pal_off:
            print(f"调色板: 0x{pal_off:08X} ({pal_banks} banks, {pal_comp})")
        else:
            print(f"调色板: 未找到! (需要手动指定 --palette)")
        if bank_table_addr is not None and bank_list:
            bank_str = ",".join(str(b) for b in bank_list)
            print(f"调色板 bank 表: 0x{bank_table_addr:08X} (base={bank_base}) → [{bank_str}]")
        if ptrs:
            ptr_str = ", ".join(f"0x{p:08X}" for p in ptrs)
            print(f"指针源: {ptr_str}")

        # 生成建议命令
        addr_hex = f"0x{offset_to_gba_address(data_offset):08X}"
        cmd = (
            f"python tiles_patcher.py export {rom_path} {addr_hex} "
            f"--format {bpp}bpp --sprite-size {w}x{h} --count {count} "
            f"--compression {compression}"
        )
        if pal_off:
            cmd += f" --palette 0x{pal_off:08X}"
        if bank_list:
            cmd += f" --bank-list {','.join(str(b) for b in bank_list)}"
        if ptrs:
            ptr_args = " ".join(f"0x{p:08X}" for p in ptrs)
            cmd += f" --pointers {ptr_args}"
        print(f"\n建议命令:\n  {cmd}")

        print()


# ─────────────────────────────────────────────
# Scan Palettes 命令
# ─────────────────────────────────────────────

def cmd_scan_palettes(args):
    """扫描整个 ROM 寻找调色板。"""
    rom_path = Path(args.rom)
    rom = rom_path.read_bytes()
    target_size = args.size
    max_results = args.max

    print(f"扫描 ROM: {rom_path.name} ({len(rom)} bytes)")
    print(f"目标调色板大小: {target_size} bytes ({target_size // 2} 色)")
    print()

    # 预计算所有指针目标 (优化搜索)
    print("构建指针索引...")
    ptr_targets = set()
    for i in range(0, len(rom) - 3, 4):
        val = struct.unpack("<I", rom[i:i+4])[0]
        if 0x08000000 <= val < 0x0A000000:
            ptr_targets.add(val - 0x08000000)

    pal_sizes = [target_size] if target_size in [32, 64, 96, 128] else [96, 64, 32, 128]
    candidates = []

    # 1. 扫描 LZ77 压缩的调色板
    print("扫描 LZ77 压缩调色板...")
    for off in range(0, len(rom) - 4, 4):
        if rom[off] != 0x10:
            continue
        dst_size = rom[off + 1] | (rom[off + 2] << 8) | (rom[off + 3] << 16)
        if dst_size not in pal_sizes:
            continue
        for swap in [False, True]:
            try:
                dec = lz77_decompress(rom[off:], swap=swap)
                if dec and len(dec) == dst_size and _is_valid_gba555(dec):
                    comp = "lz77_swap" if swap else "lz77"
                    if dec[0] == 0 and dec[1] == 0:
                        unique = len(set(dec[i:i+2] for i in range(0, len(dec), 2)))
                        if unique >= 3:
                            has_ptr = off in ptr_targets
                            candidates.append((off, dst_size, comp, has_ptr))
                    break
            except Exception:
                continue

    # 2. 扫描未压缩的调色板
    print("扫描未压缩调色板...")
    for off in range(0, len(rom) - target_size, 4):
        chunk = rom[off:off + target_size]
        if chunk[0] != 0 or chunk[1] != 0:
            continue
        if _is_valid_gba555(chunk):
            unique = len(set(chunk[i:i+2] for i in range(0, len(chunk), 2)))
            if unique >= 3:
                has_ptr = off in ptr_targets
                candidates.append((off, target_size, "none", has_ptr))

    # 3. 排序: 有指针引用的优先，然后按地址
    candidates.sort(key=lambda x: (not x[3], x[0]))

    # 分离 LZ77 和未压缩
    lz77_cands = [c for c in candidates if c[2] != "none"]
    raw_cands = [c for c in candidates if c[2] == "none"]

    print(f"\n找到 {len(candidates)} 个调色板候选")
    print(f"  LZ77 压缩: {len(lz77_cands)} 个 (其中 {sum(1 for c in lz77_cands if c[3])} 个有指针)")
    print(f"  未压缩: {len(raw_cands)} 个 (其中 {sum(1 for c in raw_cands if c[3])} 个有指针)")
    print()

    # 优先显示 LZ77 压缩的 (更可能是游戏数据)
    shown = 0
    if lz77_cands:
        print("LZ77 压缩调色板:")
        for off, size, comp, has_ptr in lz77_cands[:max_results]:
            gba_addr = offset_to_gba_address(off)
            try:
                data = lz77_decompress(rom[off:], swap=(comp == "lz77_swap"))[:16]
            except:
                data = b'\x00' * 16
            colors = []
            for j in range(0, min(8, len(data)), 2):
                val = data[j] | (data[j+1] << 8)
                r = (val & 0x1F) << 3
                g = ((val >> 5) & 0x1F) << 3
                b = ((val >> 10) & 0x1F) << 3
                colors.append(f"({r},{g},{b})")
            color_str = " ".join(colors)
            ptr_marker = " [PTR]" if has_ptr else ""
            print(f"  [{shown+1:2d}] 0x{gba_addr:08X} ({comp:9s}) {color_str}{ptr_marker}")
            shown += 1
        print()

    # 然后显示未压缩的
    if raw_cands and shown < max_results:
        print("未压缩调色板:")
        for off, size, comp, has_ptr in raw_cands[:max_results - shown]:
            gba_addr = offset_to_gba_address(off)
            data = rom[off:off + min(16, size)]
            colors = []
            for j in range(0, min(8, len(data)), 2):
                val = data[j] | (data[j+1] << 8)
                r = (val & 0x1F) << 3
                g = ((val >> 5) & 0x1F) << 3
                b = ((val >> 10) & 0x1F) << 3
                colors.append(f"({r},{g},{b})")
            color_str = " ".join(colors)
            ptr_marker = " [PTR]" if has_ptr else ""
            print(f"  [{shown+1:2d}] 0x{gba_addr:08X} (none     ) {color_str}{ptr_marker}")
            shown += 1

    if len(candidates) > max_results:
        print(f"\n  ... 还有 {len(candidates) - max_results} 个候选")

    if candidates:
        print(f"\n使用方法:")
        print(f"  python tiles_patcher.py probe {rom_path} --hex-file data.txt --palette 0x{offset_to_gba_address(candidates[0][0]):08X}")


# ─────────────────────────────────────────────
# CLI
# ─────────────────────────────────────────────

def main():
    parser = argparse.ArgumentParser(
        description="GBA ROM 图形导出导入工具",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
示例:
  # 导出 type icons (输出到 work/{romId}/tiles/)
  python tiles_patcher.py export rom.gba 0x087EE9C8 \\
    --format 4bpp --sprite-size 32x16 --count 23 \\
    --compression lz77_swap --palette 0x087EF450

  # 按 yaml 预设 / 全部预设
  python tiles_patcher.py export rom.gba --preset type_icons
  python tiles_patcher.py export rom.gba --all -o configs/POKEMON_RUBY_AXVJ00/tile

  # 混排尺寸（一个 tileset 被 64x32 + 32x32 两个 OAM sprite 共用）
  python tiles_patcher.py export rom.gba 0x083BA1A8 \\
    --format 4bpp --compression lz77_swap --palette 0x083BA168 \\
    --sprite-layout '[{"tile_offset":0,"tile_w":8,"tile_h":4,"count":1,"bank":0},
                      {"tile_offset":32,"tile_w":4,"tile_h":4,"count":1,"bank":0}]'

  # 导入修改后的 sprite（PNG 尺寸/文件名按 meta 来，导入时自动按段编码）
  python tiles_patcher.py import rom.gba tiles/ -o output.gba

  # 用 hex 字符串搜索并自动检测参数
  python tiles_patcher.py probe rom.gba --hex "000000009099999989888888"

导出粒度判定（重要）:
  · OAM 精灵的真实单位由 OAM 的 shape/size 决定，不是 8x8。
  · 判定方法：解压 tileset → 在该帧 vram.bin 定位 → 找引用它的 OAM →
    shape/size 查表得像素尺寸，tile 步进可交叉验证。
  · 被 BG map 引用的才是 BG cells，走 compose（cells/bgmap），不要当 sprite 导。
  · 参考 scripts/tilemap/classify_tilesets.py 与 docs/POKEMON_RUBY_AXVJ00/77/78。
        """,
    )
    sub = parser.add_subparsers(dest="command", required=True)

    # ── export ──
    p_export = sub.add_parser("export", help="导出 ROM 图形为 PNG")
    p_export.add_argument("rom", help="ROM 文件路径")
    p_export.add_argument("address", nargs="?", help="数据起始 GBA 地址 (如 0x087EE9C8)")
    p_export.add_argument("--format", default="4bpp",
                          choices=["1bpp", "4bpp", "8bpp", "palette", "tilemap", "raw"],
                          help="数据格式 (默认: 4bpp)")
    p_export.add_argument("--sprite-size", default="8x8",
                          help="单个 sprite 像素尺寸 (如 32x16)")
    p_export.add_argument("--count", type=int, default=1, help="sprite 数量")
    p_export.add_argument(
        "--sprite-layout",
        default=None,
        help=('混排尺寸：一个 tileset 被不同尺寸 sprite 共用时，用 JSON 列出各段，'
              '如 \'[{"tile_offset":0,"tile_w":8,"tile_h":4,"count":1,"bank":0},'
              '{"tile_offset":32,"tile_w":4,"tile_h":4,"count":1,"bank":0}]\'。'
              '给出后优先于 --sprite-size/--count'),
    )
    p_export.add_argument("--compression", default="auto",
                          choices=["none", "lz77", "lz77_swap", "auto"],
                          help="压缩格式 (默认: auto)")
    p_export.add_argument("--raw-size", help="原始数据大小 (bytes, 仅 none 压缩时使用)")
    p_export.add_argument("--palette", help="调色板 GBA 地址")
    p_export.add_argument("--bank-list", help="每个 sprite 使用的调色板 bank 索引 (逗号分隔, 如 0,0,1,1,...)")
    p_export.add_argument("--pointers", nargs="*", help="指针源 GBA 地址列表")
    p_export.add_argument("--no-scan", action="store_true",
                          help="禁用自动指针扫描")
    p_export.add_argument("--name", help="数据名称 (默认用地址)")
    p_export.add_argument("--palette-size", type=int, default=96,
                          help="调色板大小 (bytes, 默认 96)")
    p_export.add_argument(
        "--preset",
        help="预设 id，读取 configs/<gameId>.yaml 的 tiles.presets",
    )
    p_export.add_argument(
        "--all",
        action="store_true",
        help="导出 tiles.presets 中的全部预设（与 --preset / address 互斥）",
    )
    p_export.add_argument(
        "--config",
        help="游戏 yaml（默认 configs/<rom_stem>.yaml）",
    )
    p_export.add_argument("-o", "--output", help="输出目录 (默认: work/{romId}/tiles)")

    # ── import ──
    p_import = sub.add_parser("import", help="将 PNG 导入回 ROM")
    p_import.add_argument("rom", help="ROM 文件路径")
    p_import.add_argument("tiles_dir", help="tiles 目录路径")
    p_import.add_argument("-o", "--output", help="输出 ROM 路径 (默认: xxx_patched.gba)")
    p_import.add_argument(
        "--only", action="append", default=None,
        help="只导入指定图块数据地址（可重复/逗号分隔），如 0x0836D268",
    )
    p_import.add_argument(
        "--reloc-base", default=None,
        help="超槽重定位搜索起点 GBA 地址（默认 0x09200000，结果 4 字节对齐）",
    )
    p_import.add_argument("--no-snap-palette", action="store_true",
                          help="导入时不对 PNG 颜色做调色板相似度吸附 (默认开启)")
    p_import.add_argument("--palette-threshold", type=int, default=None,
                          help="相似度阈值 (平方 RGB 距离)，超过则保留原色不吸附 (默认无限制)")
    p_import.add_argument(
        "-a", "--new-palette", metavar="ADDR",
        help="缺色写入「新调色板」到指定 GBA 地址并改指针（不改原共享板，防冲突；"
             "如 0x09200000）。指定后关闭颜色吸附",
    )

    # ── fix-palette ──
    p_fix = sub.add_parser("fix-palette",
                           help="比较 PNG 与 meta 调色板，把相似颜色吸附到调色板条目")
    p_fix.add_argument("rom", help="ROM 文件路径 (用于读取调色板)")
    p_fix.add_argument("tiles_dir", help="tiles 目录路径")
    p_fix.add_argument("--threshold", type=int, default=None,
                       help="相似度阈值 (平方 RGB 距离)，超过则保留原色 (默认无限制)")
    p_fix.add_argument("--dry-run", action="store_true",
                       help="只打印将被替换的颜色，不写入 PNG")

    # ── probe ──
    p_probe = sub.add_parser("probe", help="在 ROM 中搜索数据并自动检测参数")
    p_probe.add_argument("rom", help="ROM 文件路径")
    p_probe.add_argument("--bin", help="mgba 导出的 .bin 文件路径")
    p_probe.add_argument("--hex", help="要搜索的 hex 字符串 (支持空格分隔)")
    p_probe.add_argument("--hex-file", help="包含 hex 字符串的文件路径")
    p_probe.add_argument("--palette", help="手动指定调色板 GBA 地址")

    # ── scan-palettes ──
    p_scan = sub.add_parser("scan-palettes", help="扫描 ROM 中所有调色板")
    p_scan.add_argument("rom", help="ROM 文件路径")
    p_scan.add_argument("--size", type=int, default=96,
                        help="调色板大小 (32/64/96/128, 默认 96)")
    p_scan.add_argument("--max", type=int, default=20,
                        help="最多显示几个 (默认 20)")

    args = parser.parse_args()

    if args.command == "export":
        cmd_export(args)
    elif args.command == "import":
        cmd_import(args)
    elif args.command == "fix-palette":
        cmd_fix_palette(args)
    elif args.command == "probe":
        cmd_probe(args)
    elif args.command == "scan-palettes":
        cmd_scan_palettes(args)


if __name__ == "__main__":
    main()
