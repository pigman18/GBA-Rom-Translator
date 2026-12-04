#!/usr/bin/env python3
"""scripts/encounter/inject_pc386.py — 生成「内存注入 386 只 + 游戏内存档」的 bot 场景。

为什么不直接改存档扇区（见 complete_sav.py 的尝试与踩坑）：
  Gen3 存档每扇区有 A/B 两份拷贝 + 全存档 counter 一致性校验，手工改扇区
  极易让游戏判定存档无效（实测：改完读档直接进新游戏）。
  ⇒ 更稳的做法：**读档后把 386 只写进运行时的 gPokemonStorage（EWRAM），
     再让游戏自己「レポート」存档** —— 扇区/拷贝/校验和全由游戏生成，必有效。

产物：一个 bot 场景 .lua（preamble → 大 poke → 打开存档菜单按「是」保存）。
配合：
  python bot/run.py POKEMON_RUBY_AXVJ00 _inject_pc386 \
      --save bot/scenes/POKEMON_RUBY_AXVJ00/saves/Route118_68-7.sav \
      --keep-sav --timeout 420
跑完 --> work/.../_inject_pc386/<ts>/translated/final.sav 即补全后的存档。

gPokemonStorage EWRAM 地址：0x0202FDBC（实测：读档后 418/420 槽与原存档一致）。
盒子数组在该结构 +0x04 起，每只 80B。
"""
from __future__ import annotations

import argparse
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "bot" / "tools"))
sys.path.insert(0, str(ROOT / "scripts" / "encounter"))
from savedit import rebuild  # noqa: E402
import complete_sav as C  # noqa: E402

DEFAULT_ROM = ROOT / "roms" / "origin" / "POKEMON_RUBY_AXVJ00.gba"
DEFAULT_BASE = ROOT / "bot" / "scenes" / "POKEMON_RUBY_AXVJ00" / "saves" / "Route118_68-7.sav"
GPOKEMONSTORAGE = 0x0202FDBC   # 实测 EWRAM 地址

HEADER = """-- 自动生成，请勿手改（scripts/encounter/inject_pc386.py）
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()
L.preamble(api)
api.shot("inj_ov")
-- ★ 把 386 只写进 gPokemonStorage 内存（EWRAM {base:#x} + 0x04 起，80B/只）
api.poke{{
"""

FOOTER = """}
api.shot("inj_after_poke")
-- 打开系统菜单 → レポート → 是（默认项）
L.open_menu_at(api, L.MENU.SAVE)
api.shot("inj_menu")
api.tap("A", 4, 90)
api.shot("inj_confirm1")      -- 「要把活跃表现记录到报告里吗?」
api.tap("A", 4, 90)
api.shot("inj_confirm2")      -- 「要覆盖之前写入的记录吗?」← 需要第二次 A
api.tap("A", 4, 60)
-- 存档动画（写盘约 3 秒 ≈ 180 帧，这里铺 900 帧兜住）
api.burst("inj_saving", 90, 10)
api.shot("inj_saved")
-- 存档完成的提示条：A 关闭后再退回野外
api.tap("A", 4, 90)
api.burst("inj_done_f", 12, 8)
api.shot("inj_done")
L.exit_to_overworld(api, 6, "inj_closed")
return api.S
"""


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--rom", type=Path, default=DEFAULT_ROM)
    ap.add_argument("--base", type=Path, default=DEFAULT_BASE, help="取玩家 otId；也是运行时读的存档")
    ap.add_argument("--ewram-base", type=lambda x: int(x, 0), default=GPOKEMONSTORAGE)
    ap.add_argument("--out-lua", type=Path,
                    default=ROOT / "bot" / "scenes" / "POKEMON_RUBY_AXVJ00" / "_inject_pc386.lua")
    a = ap.parse_args()

    rom = a.rom.read_bytes()
    lg, _ = rebuild(a.base.read_bytes())
    otid = C.read_player_otid(lg)
    ids = C.real_species_ids()

    box_base = a.ewram_base + 4  # 盒子数组
    writes = []   # (addr, value)
    # 先清空全部 420 槽（避免残留旧怪）
    for i in range(420):
        for off in range(0, 80, 4):
            writes.append((box_base + i * 80 + off, 0))
    # 再写 386 只
    for i, internal_id in enumerate(ids):
        jp = C.read_jp_name(rom, internal_id)
        mon = C.build_box_mon(internal_id, jp, otid, C.exp_for_level5(rom, internal_id))
        for off in range(0, 80, 4):
            val = struct.unpack_from("<I", mon, off)[0]
            writes.append((box_base + i * 80 + off, val))

    lines = [HEADER.format(base=a.ewram_base)]
    for addr, val in writes:
        lines.append("  {addr=0x%08X, width=4, value=0x%08X},\n" % (addr, val))
    lines.append(FOOTER)
    a.out_lua.write_text("".join(lines), encoding="utf-8")

    total = 420 * 20 + 386 * 20
    print(f"[OK] otId=0x{otid:08X}  386 只  写点 {total} 条 (清 420 槽 + 写 386 只)")
    print(f"[OK] 场景 -> {a.out_lua}  ({a.out_lua.stat().st_size} bytes)")
    print("下一步：python bot/run.py POKEMON_RUBY_AXVJ00 _inject_pc386 "
          f"--save {a.base} --keep-sav --timeout 420")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
