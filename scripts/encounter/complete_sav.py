#!/usr/bin/env python3
"""scripts/encounter/complete_sav.py — 离线补全 .sav：把 1..386 号全国图鉴全部写入 PC 盒子。

═══════════════════════════════════════════════════════════════════════════════
这是做什么的
═══════════════════════════════════════════════════════════════════════════════
用户目标：「386 只全部抓齐，用来补全 sav」。本工具直接把这些宝可梦写进
存档的 **PokemonStorage（PC 盒子）区**，然后重算扇区校验和，产出一份游戏可
正常读取的 .sav —— 不需要逐只战斗抓 386 次（那要跑几百场战斗，慢且脆）。

每只怪都是**合法的加密 BoxPokemon 结构**（复用 build_mon.py 的加密算法）：
  · species  = 日版**内部种族 id**：1..251 ∪ 277..411（252..276 是 25 个旧 Unown 空位）
  · level    = 5（按 gBaseStats 成长曲线取「Lv6 阈值−1」，六条曲线都精确 Lv5）
  · nickname = 该种族**日文原名**（ROM 0x081CA354）——
               这样 MonName_ForDisplay 判定为「未改名」，游戏里显示**中文译名**（= 不改名）
  · otId     = 玩家自己的训练家 id（SaveBlock2 +0x0A 的 u32），与原版怪一致
  · flags    = hasSpecies 置位（0x02），否则盒子当空槽

═══════════════════════════════════════════════════════════════════════════════
存档结构（实证，见 bot/tools/{savlib,savedit}.py）
═══════════════════════════════════════════════════════════════════════════════
  逻辑存档 128KB = 32 个 4KB 扇区按 sector_id 拼接。
  PokemonStorage 逻辑偏移 0x5000，占扇区 5..13（0x83D8 字节）。
  盒子数组从 PS+0x04 起（实测前 4 字节是 currentBox + 3B 占位），
  每只 80 字节，14 盒 × 30 位 = 420 槽位（386 只全部装得下：12 满盒 + 第 13 盒 26 只）。

═══════════════════════════════════════════════════════════════════════════════
用法
═══════════════════════════════════════════════════════════════════════════════
    # 生成补全版 sav（默认基于 Route118 场景存档）
    python scripts/encounter/complete_sav.py \
        --base bot/scenes/POKEMON_RUBY_AXVJ00/saves/Route118_68-7.sav \
        --out  roms/outputs/POKEMON_RUBY_AXVJ00_pc386.sav

    # 只校验一份 sav 的盒子覆盖（不写）
    python scripts/encounter/complete_sav.py --verify roms/outputs/POKEMON_RUBY_AXVJ00_pc386.sav
"""
from __future__ import annotations

import argparse
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "bot" / "tools"))
sys.path.insert(0, str(ROOT / "scripts" / "encounter"))

from savedit import rebuild, sector_checksum, SECTOR, FOOTER, FLASH_1M, SIG  # noqa: E402
from build_mon import build_mon  # noqa: E402

SPECIES_H = ROOT / "tools" / "pokeruby" / "include" / "constants" / "species.h"
DEFAULT_ROM = ROOT / "roms" / "origin" / "POKEMON_RUBY_AXVJ00.gba"
DEFAULT_BASE = ROOT / "bot" / "scenes" / "POKEMON_RUBY_AXVJ00" / "saves" / "Route118_68-7.sav"

# ── 存档内偏移（实证）────────────────────────────────────────────────────────
SB2_OFF = 0x00000
O_PLAYER_TRAINER_ID = 0x0A          # struct SaveBlock2: u8 playerTrainerId[4] → 当 u32 即 otId
PS_OFF = 0x5000                     # PokemonStorage 逻辑偏移
PS_SIZE = 0x83D8                    # PokemonStorage 结构大小
PS_BOXES_OFF = 0x04                 # 盒子数组在 PS 结构内的偏移（前 4 字节 currentBox+占位）
BOXES = 14
BOX_SLOTS = 30
MON_BOX_SIZE = 80
PS_BOXES_SIZE = BOXES * BOX_SLOTS * MON_BOX_SIZE   # 0x8340

# ★ 扇区载荷：每个 4KB 扇区里 **只有前 0xF80 字节**属于 SaveBlock 数据，
#   [0xF80, 0xFF4) 是 0x74 字节填充，末尾 12B 是 footer。
#   ⇒ PokemonStorage 结构是按 0xF80 条带化存放的：PS 偏移 p 落在
#   (5 + p//0xF80) 号扇区的 (p%0xF80) 处。
#   早期误用 0xFF4 会把后面的怪整体错位 0x74/扇区，游戏读到乱码；
#   实测（运行时内存注入 → 游戏自存 → 反解）得到真值 0xF80。
FILL = 0xF80                        # 每扇区有效载荷
PS_FIRST_SECTOR = PS_OFF // SECTOR  # 5
PS_NSEC = (PS_SIZE + FILL - 1) // FILL   # 9 → 扇区 5..13

# 日文原名表（MonName.c 里：JP_TABLE=0x081CA354, stride 6, count 412）
JP_TABLE_ADDR = 0x081CA354
JP_STRIDE = 6
ROM_BASE = 0x08000000

LEVEL = 5

# 种族基础数据表（gBaseStats）：文件偏移 0x1D09E8，步长 0x1C，**索引 = 内部id-1**
#   +0x13 = growthRate（0 中速 / 1  erratic / 2  fluctuation / 3 中慢 / 4 快 / 5 慢）
#   用它对每种族的成长曲线取「恰好在 Lv5」的经验值，避免中慢/慢曲线只显示 Lv4。
BASE_STATS_FILE_OFF = 0x1D09E8
BASE_STATS_STRIDE = 0x1C
O_GROWTH = 0x13


def real_species_ids() -> list[int]:
    """日版 ROM 里 386 个真实种族内部 id。

    ★ 不要用全国图鉴顺序重排，也不要用 pokeruby species.h 的 id：
      日版内部顺序与美版 decomp **不一致**（实测 ROM 名字表 353=マイナン/Minun、
      354=プラスル/Plusle，而美版 species.h 正好相反），按名字重排会错。
      日版内部种族 id 的真相：1..251 真实（妙蛙种子..雪拉比），252..276 是
      25 个空位（无名字），277..411 真实（木守宫..风铃铃），412=蛋。
      ⇒ 386 个真实种族 = 1..251 ∪ 277..411，共 251+135=386。
    直接用这些 id，每只从 ROM 名字表取**它自己**的日文名，绝不串味。
    """
    return list(range(1, 252)) + list(range(277, 412))


def read_player_otid(logical: bytes) -> int:
    return struct.unpack_from("<I", logical, SB2_OFF + O_PLAYER_TRAINER_ID)[0]


def read_jp_name(rom: bytes, internal_id: int) -> bytes:
    """读该内部种族 id 的日文原名（6 字节，含 0xFF 终结）。"""
    off = JP_TABLE_ADDR - ROM_BASE + internal_id * JP_STRIDE
    return rom[off:off + JP_STRIDE]


def growth_rate(rom: bytes, internal_id: int) -> int:
    """该内部 id 的成长曲线（0..5），见 BASE_STATS_* 注释。"""
    return rom[BASE_STATS_FILE_OFF + (internal_id - 1) * BASE_STATS_STRIDE + O_GROWTH]


def exp_at_level(n: int, growth: int) -> int:
    """Gen3 六条成长曲线在等级 n 的经验值阈值（整数口径）。"""
    n3 = n * n * n
    if growth == 0:                       # medium fast
        return n3
    if growth == 1:                       # erratic
        return n3 * (100 - n) // 50 if n <= 50 else n3 * (150 - n) // 100
    if growth == 2:                       # fluctuating
        return n3 * (24 + n) // 50 if n <= 15 else n3 * (14 + n) // 50
    if growth == 3:                       # medium slow
        return 6 * n3 // 5 - 15 * n * n + 100 * n - 140
    if growth == 4:                       # fast
        return 4 * n3 // 5
    return 5 * n3 // 4                    # slow


def exp_for_level5(rom: bytes, internal_id: int) -> int:
    """取「等级恰为 5」的经验值：= Lv6 阈值 - 1（对取整差异更稳）。"""
    g = growth_rate(rom, internal_id)
    return max(exp_at_level(5, g), exp_at_level(6, g) - 1)


def make_pid(internal_id: int) -> int:
    """每个种族一个确定且唯一的 personality（%25==0 → 性格=勤奋，便于复现/核对）。"""
    base = (0x1A2B3C4D + internal_id * 0x9E37) & 0xFFFFFFFF
    return base - (base % 25)


def build_box_mon(internal_id: int, jp_name6: bytes, otid: int, exp: int) -> bytes:
    """构造一只 80 字节 BoxPokemon。"""
    # nickname 必须是日文原名才能让 MonName_ForDisplay 显示中文译名（=不改名）
    nick = (jp_name6 + b"\xFF" * 10)[:10]
    mon = build_mon(
        species=internal_id,
        level=LEVEL,
        ot_id=otid,
        nickname_hex=nick,
        personality=make_pid(internal_id),
        nature=0,
        exp=exp,
    )
    b = bytearray(mon[:MON_BOX_SIZE])   # 100B → 前 80B 即盒子格式
    b[0x13] = 0x02                      # flags: hasSpecies=1（不影响 checksum / 加密钥匙）
    return bytes(b)


def read_ps(logical: bytes) -> bytearray:
    """把跨扇区条带化的 PokemonStorage 收拢成一个连续 0x83D8 缓冲。"""
    ps = bytearray(PS_SIZE)
    for k in range(PS_NSEC):
        sid = PS_FIRST_SECTOR + k
        base = k * FILL
        take = min(FILL, PS_SIZE - base)
        if take <= 0:
            break
        ps[base:base + take] = logical[sid * SECTOR:sid * SECTOR + take]
    return ps


def scatter_ps(logical: bytearray, ps: bytes) -> None:
    """把连续 PS 缓冲按条带写回 logical 的对应扇区（只写数据区，不碰 footer）。"""
    for k in range(PS_NSEC):
        sid = PS_FIRST_SECTOR + k
        base = k * FILL
        take = min(FILL, PS_SIZE - base)
        if take <= 0:
            break
        logical[sid * SECTOR:sid * SECTOR + take] = ps[base:base + take]


def write_all_boxes(ps: bytearray, rom: bytes, otid: int) -> list[int]:
    """清空 14 盒后，把 386 个真实种族顺序写入 PS 缓冲；返回写入的内部 id 顺序。"""
    start = PS_BOXES_OFF
    ps[start:start + PS_BOXES_SIZE] = b"\x00" * PS_BOXES_SIZE
    order: list[int] = []
    for internal_id in real_species_ids():
        jp = read_jp_name(rom, internal_id)
        mon = build_box_mon(internal_id, jp, otid,
                            exp_for_level5(rom, internal_id))
        off = start + len(order) * MON_BOX_SIZE
        ps[off:off + MON_BOX_SIZE] = mon
        order.append(internal_id)
    return order


def sid_all_phys(buf: bytes) -> dict[int, list[int]]:
    """sid → 所有承载该 sid 的物理扇区下标（Gen3 每扇区有 A/B 两份拷贝）。"""
    m: dict[int, list[int]] = {}
    for i in range(32):
        sec = buf[i * SECTOR:(i + 1) * SECTOR]
        if len(sec) < SECTOR:
            break
        if int.from_bytes(sec[FOOTER + 4:FOOTER + 8], "little") != SIG:
            continue
        sid = sec[FOOTER] | (sec[FOOTER + 1] << 8)
        if sid > 31:
            continue
        m.setdefault(sid, []).append(i)
    return m


def writeback_touched(buf: bytes, logical: bytearray, sids: range) -> bytes:
    """把逻辑扇区的**数据区**写回该 sid 的**所有**物理拷贝并各自重算校验和。

    ★ 必须两份都写：Gen3 每个扇区保存 A/B 两份（不同 save counter）。实测
      只写高 counter 那份时，游戏读档却取了另一份旧拷贝（盒子仍是旧的 39 只），
      所以这里把数据区覆盖到全部拷贝、各自保留自己的 footer 并重算 checksum。
    """
    m = sid_all_phys(buf)
    out = bytearray(buf[:FLASH_1M])
    for sid in sids:
        src_data = logical[sid * SECTOR:sid * SECTOR + FILL]   # 只取数据区(0xFF4)
        for phys in m.get(sid, []):
            s = phys * SECTOR
            out[s:s + FILL] = src_data
            ck = sector_checksum(bytes(out[s:s + SECTOR]))
            out[s + FOOTER + 2] = ck & 0xFF
            out[s + FOOTER + 3] = (ck >> 8) & 0xFF
    if len(buf) > FLASH_1M:
        out += buf[FLASH_1M:]
    return bytes(out)


def do_complete(base: Path, rom_path: Path, out: Path) -> int:
    buf = base.read_bytes()
    logical, where = rebuild(buf)
    if not where:
        raise SystemExit(f"[ERR] {base} 不是有效 Gen3 存档（扇区签名不足）")
    rom = rom_path.read_bytes()

    otid = read_player_otid(logical)
    logical = bytearray(logical)
    ps = read_ps(logical)
    order = write_all_boxes(ps, rom, otid)
    scatter_ps(logical, ps)

    # PS 在扇区 5..13
    first_sid = PS_FIRST_SECTOR
    last_sid = PS_FIRST_SECTOR + PS_NSEC - 1
    outbuf = writeback_touched(buf, logical, range(first_sid, last_sid + 1))
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(outbuf)

    print(f"[OK] 基础存档 : {base}")
    print(f"[OK] 玩家 otId: 0x{otid:08X}")
    print(f"[OK] 写入 {len(order)} 只（386 个真实种族：内部 id 1..251 + 277..411）")
    print(f"[OK] 盒子占用 : {len(order)//BOX_SLOTS} 满盒 + 余 {len(order)%BOX_SLOTS}")
    print(f"[OK] 重算扇区 : {first_sid}..{last_sid}")
    print(f"[OK] 输出     : {out}  ({len(outbuf)}B)")
    verify(out)
    return 0


def level_of(rom: bytes, internal_id: int, exp: int) -> int:
    """由经验值与该种族成长曲线反推等级。"""
    g = growth_rate(rom, internal_id)
    lv = 1
    while lv < 100 and exp >= exp_at_level(lv + 1, g):
        lv += 1
    return lv


def verify(path: Path) -> int:
    buf = Path(path).read_bytes()
    logical, where = rebuild(buf)
    if not where:
        print(f"[-- ] {path}: 无效存档")
        return 1
    rom = DEFAULT_ROM.read_bytes()
    # 校验每个物理扇区 checksum（A/B 两份都查）
    bad = 0
    for phys in range(32):
        sec = buf[phys * SECTOR:(phys + 1) * SECTOR]
        if len(sec) < SECTOR or int.from_bytes(sec[FOOTER + 4:FOOTER + 8], "little") != SIG:
            continue
        old = sec[FOOTER + 2] | (sec[FOOTER + 3] << 8)
        if old != sector_checksum(sec):
            bad += 1
    # 逐盒解码
    from build_mon import decrypt_substructs
    ps = read_ps(logical)
    start = PS_BOXES_OFF
    species_list: list[int] = []
    levels: list[int] = []
    badchk = 0
    per_box = [0] * BOXES
    for bi in range(BOXES):
        for si in range(BOX_SLOTS):
            off = start + (bi * BOX_SLOTS + si) * MON_BOX_SIZE
            b = ps[off:off + MON_BOX_SIZE]
            pers = struct.unpack_from("<I", b, 0)[0]
            if pers == 0:
                continue
            otid = struct.unpack_from("<I", b, 4)[0]
            chk = struct.unpack_from("<H", b, 0x1C)[0]
            blocks, rchk = decrypt_substructs(b[0x20:0x50], pers, otid)
            sp = struct.unpack_from("<H", blocks["G"], 0)[0]
            exp = struct.unpack_from("<I", blocks["G"], 4)[0]
            if rchk != chk:
                badchk += 1
            species_list.append(sp)
            levels.append(level_of(rom, sp, exp))
            per_box[bi] += 1
    n = len(species_list)
    want = set(real_species_ids())
    got = set(species_list)
    dup = n - len(got)
    lv_bad = sum(1 for lv in levels if lv != LEVEL)
    print(f"[VERIFY] {Path(path).name}: 盒子怪 {n} 只  盒子分布={per_box}")
    print(f"[VERIFY] 扇区校验 {'全部一致' if bad==0 else f'{bad} 个不一致!'}  "
          f"mon checksum 失败={badchk}  重复={dup}")
    print(f"[VERIFY] 等级 {'全部 Lv%d ✅' % LEVEL if lv_bad == 0 else f'{lv_bad} 只不是 Lv{LEVEL}!'}")
    print(f"[VERIFY] 覆盖内部id {len(got)}/{len(want)}"
          f"{'  ✅ 1..386 齐' if got == want else '  ❌ 有缺/多余: ' + str(sorted(want-got)[:10])}")
    return 0 if (bad == 0 and badchk == 0 and got == want and lv_bad == 0) else 1


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--base", type=Path, default=DEFAULT_BASE, help="基础 .sav（保留其队伍/玩家）")
    ap.add_argument("--rom", type=Path, default=DEFAULT_ROM, help="读日文原名表的 ROM")
    ap.add_argument("--out", type=Path, default=ROOT / "roms" / "outputs" /
                    "POKEMON_RUBY_AXVJ00_pc386.sav")
    ap.add_argument("--verify", type=Path, default=None, help="只校验一份已有 sav")
    a = ap.parse_args()
    if a.verify:
        return verify(a.verify)
    return do_complete(a.base, a.rom, a.out)


if __name__ == "__main__":
    raise SystemExit(main())
