#!/usr/bin/env python3
"""给存档里某只宝可梦写入宝可病毒（Pokérus），并正确处理加密与校验子。

── 为什么需要 ────────────────────────────────────────────────────────────
Pokérus 存在 **加密区** 的 Misc 子结构（Misc+0x00 一个字节：
高 4 位 = strain，低 4 位 = 剩余天数）。直接改明文字节会被游戏判成坏数据，
必须同时重算 checkword（+0x1C 的 u16，日版算法 = 48 字节 u16 累加）。

── 子结构顺序 ────────────────────────────────────────────────────────────
pid%24 决定 4 个子结构的排列。日版与 pokeruby 表有错位，本脚本不硬编码：
用 **Growth 子结构第一个 u16 = 物种编号** 反推顺序（--species 必须给对），
再校验 checkword 是否等于存档里的值。

── 用法 ──────────────────────────────────────────────────────────────────
  # 预览
  python scripts/saves/set_pokerus.py --sav <src.sav> --mon 0 --species 257
  # 真写（另存新文件，不覆盖原档）
  python scripts/saves/set_pokerus.py --sav <src.sav> --mon 0 --species 257 \
      --apply --out bot/scenes/POKEMON_RUBY_AXVJ00/saves/summary_pokerus.sav
  # 顺便把该只的明文 status 清零（有异常状态时摘要不显示 Pokérus 图标）
  ... --clear-status
  # 注意：读档时 UpdatePartyPokerusTime 会按 RTC 天数把病毒治愈（低 4 位清零）；
  # 场景里若要在「感染期」截图，需要在读档后用 api.poke 把该只的密文 word
  # 与 checkword 恢复成存档值（见 summary_pokerus.lua）。
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "bot" / "tools"))
from savedit import rebuild, SB1_OFF, sector_checksum, SECTOR, FOOTER  # noqa: E402

MON = 100
O_PARTY, O_COUNT = 0x238, 0x234

ORDER = [
    [0, 1, 2, 3], [0, 1, 3, 2], [0, 2, 1, 3], [0, 3, 1, 2],
    [0, 2, 3, 1], [0, 3, 2, 1], [1, 0, 2, 3], [1, 0, 3, 2],
    [2, 0, 1, 3], [3, 0, 1, 2], [2, 0, 3, 1], [3, 0, 2, 1],
    [1, 2, 0, 3], [1, 3, 0, 2], [2, 1, 0, 3], [3, 1, 0, 2],
    [2, 3, 0, 1], [3, 2, 0, 1], [1, 2, 3, 0], [1, 3, 2, 0],
    [2, 1, 3, 0], [3, 1, 2, 0], [2, 3, 1, 0], [3, 2, 1, 0],
]


def u16(b, o): return int.from_bytes(b[o:o + 2], "little")
def u32(b, o): return int.from_bytes(b[o:o + 4], "little")


def decrypt(m: bytes, key: int) -> bytearray:
    raw = bytearray(m[0x20:0x50])
    for i in range(0, 48, 4):
        raw[i:i + 4] = (u32(raw, i) ^ key).to_bytes(4, "little")
    return raw


def encrypt(raw: bytes, key: int) -> bytes:
    out = bytearray(raw)
    for i in range(0, 48, 4):
        out[i:i + 4] = (u32(out, i) ^ key).to_bytes(4, "little")
    return bytes(out)


def checkword(raw: bytes) -> int:
    total = 0
    for k in range(0, 48, 2):
        total = (total + u16(raw, k)) & 0xFFFF
    return total


def find_growth_slot(raw: bytes, species: int):
    for m in range(24):
        slot = ORDER[m].index(0)
        if u16(raw, slot * 12) == species:
            return m, slot
    return None, None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--sav", required=True)
    ap.add_argument("--mon", type=int, default=0, help="队伍第几只（0-based）")
    ap.add_argument("--species", type=int, required=True, help="该只的物种编号（用于反推子结构顺序）")
    ap.add_argument("--pokerus", type=lambda s: int(s, 0), default=0x11,
                    help="写入字节，默认 0x11（strain1 / 剩1天）")
    ap.add_argument("--clear-status", action="store_true")
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--out", default=None)
    a = ap.parse_args()

    sav = Path(a.sav)
    buf = sav.read_bytes()
    logical, where = rebuild(buf)
    cnt = logical[SB1_OFF + O_COUNT]
    print(f"{sav.name}  partyCount={cnt}")
    if not (0 <= a.mon < cnt):
        print(f"[ERR] --mon {a.mon} 超出队伍（0..{cnt-1}）")
        return 2

    base = SB1_OFF + O_PARTY + a.mon * MON
    m = bytearray(logical[base:base + MON])
    pid, otid = u32(m, 0), u32(m, 4)
    key = pid ^ otid
    raw = decrypt(bytes(m), key)
    cw_stored = u16(m, 0x1C)
    print(f"mon#{a.mon} pid={pid:08X} otid={otid:08X} pid%24={pid % 24}"
          f" checkword={cw_stored:04X} 计算={checkword(bytes(raw)):04X}")

    order, gslot = find_growth_slot(bytes(raw), a.species)
    if order is None:
        print(f"[ERR] 找不到 Growth 子结构（species={a.species}）；"
              f"确认 --species 是否正确")
        return 3
    mslot = ORDER[order].index(3)
    print(f"子结构顺序={ORDER[order]}  Growth=slot{gslot}  Misc=slot{mslot}")
    print(f"Misc 当前: pokerus=0x{raw[mslot * 12]:02X}"
          f" metLocation={raw[mslot * 12 + 1]}")

    raw[mslot * 12] = a.pokerus & 0xFF
    if a.clear_status:
        m[0x50:0x54] = b"\x00\x00\x00\x00"
        print("明文 status 已清零")
    cw = checkword(bytes(raw))
    print(f"写入 pokerus=0x{a.pokerus:02X}  checkword {cw_stored:04X} -> {cw:04X}")

    enc = encrypt(bytes(raw), key)
    new_m = bytearray(m)
    new_m[0x20:0x50] = enc
    new_m[0x1C:0x1E] = cw.to_bytes(2, "little")
    new_m[0x1E:0x20] = b"\x00\x00"

    # 回读校验
    chk = decrypt(bytes(new_m), key)
    print(f"回读：pokerus=0x{chk[mslot * 12]:02X}"
          f" checkword={u16(new_m, 0x1C):04X}"
          f" 计算={checkword(bytes(chk)):04X}")

    if not a.apply:
        print("[dry-run] 未写盘；确认后加 --apply --out <新文件>")
        return 0
    if not a.out:
        print("[ERR] --apply 需要 --out")
        return 2

    out = bytearray(buf[:131072])
    logical[base:base + MON] = new_m
    touched = range(1, (0x1000 + 0x3AC0 + SECTOR - 1) // SECTOR)
    for sid in touched:
        if sid not in where:
            continue
        phys = where[sid]
        s = phys * SECTOR
        out[s:s + SECTOR] = logical[sid * SECTOR:(sid + 1) * SECTOR]
        ck = sector_checksum(bytes(out[s:s + SECTOR]))
        out[s + FOOTER + 2] = ck & 0xFF
        out[s + FOOTER + 3] = (ck >> 8) & 0xFF
    if len(buf) > 131072:
        out += buf[131072:]
    Path(a.out).write_bytes(bytes(out))
    print(f"[OK] 写出 {a.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
