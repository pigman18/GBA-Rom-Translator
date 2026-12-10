#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""tile_safety.py — 只读取证：跨场景统计 VRAM 中「图块（tile）地址区间」的占用情况。

用途：判断把文字 tile 的可用上限从 0x1F0 放宽后，哪些地址区间在已采集的画面里
从未被游戏使用（可安全写字模），哪些始终被占用。

判据（每帧按 io.bin 现读，按绝对 VRAM 地址统计，不按 tile 号）：
  占用 = 以下三类地址的并集
    A. 任一启用 BG 的 tilemap 所引用的 tile 的数据区
         tile 数据地址 = charBase*0x4000 + 32*tile   (4bpp)
                       = charBase*0x4000 + 64*tile   (8bpp)
         tile 索引 10 位，4bpp 可跨到下一个 char block
    B. 任一启用 BG 的 tilemap（screen base）自身所占的地址
    C. OBJ 精灵图块区：直接取 0x06010000..0x06017FFF 中「内容非零」的 32 字节单位
         （不解析 OAM 位域，避免解析错误；内容非零 = 有图形数据）
  另外，BG0-3 的图块数据区取「内容非零」的 32 字节单位，作为「有数据但未被引用」
  的参考（这类地址可能是别的界面要用的预载图形，不能仅凭本帧判定可覆盖）。

统计单位：32 字节（= 一个 4bpp 8x8 tile）。
VRAM 96KB = 3072 个单位；其中 OBJ 区是单位 2048..4095。

采样：每个 run 的每一侧最多取 --max-frames 帧（均匀抽样），默认 12。
只读，不写任何文件（除非 --out 指定 json）。

用法：
    python scripts/tilemap/tile_safety.py work/<gameId>/bot [--max-frames 12] [--out x.json]
"""
import argparse
import json
import os
import struct
import sys
from collections import defaultdict

UNIT = 32
UNITS = 0x18000 // UNIT          # 3072
OBJ_BASE_UNIT = 0x10000 // UNIT  # 2048
MAP_BYTES = 0x800
SIZE_BLOCKS = {0: 1, 1: 2, 2: 2, 3: 4}


def bg_list(io):
    dispcnt = struct.unpack_from("<H", io, 0)[0]
    out = []
    for bg in range(4):
        cnt = struct.unpack_from("<H", io, 8 + 2 * bg)[0]
        if dispcnt & (1 << (8 + bg)):
            out.append((bg, cnt))
    return out


def units_in(lo, hi):
    """字节区间 [lo, hi) 覆盖的 32B 单位下标。"""
    return range(lo // UNIT, (hi + UNIT - 1) // UNIT)


def frame_units(vram, io):
    """返回 (occupied, has_data) 两个 set，元素是 32B 单位下标。"""
    occ = set()
    for _bg, cnt in bg_list(io):
        cb = (cnt >> 2) & 3
        bpp8 = bool(cnt & 0x80)
        step = 64 if bpp8 else 32
        mb = ((cnt >> 8) & 0x1F) * MAP_BYTES
        blocks = SIZE_BLOCKS[(cnt >> 14) & 3]
        # B. tilemap 自身
        for u in units_in(mb, mb + blocks * MAP_BYTES):
            occ.add(u)
        # A. 引用到的 tile 数据
        step_units = step // UNIT
        base = cb * 0x4000
        for blk in range(blocks):
            for k in range(1024):
                t = struct.unpack_from("<H", vram, mb + blk * MAP_BYTES + 2 * k)[0] & 0x3FF
                a = base + step * t
                if a < 0x18000:
                    for u in units_in(a, a + step):
                        occ.add(u)
    # C. OBJ 区内容非零
    for u in range(OBJ_BASE_UNIT, UNITS):
        a = u * UNIT
        if any(vram[a:a + UNIT]):
            occ.add(u)
    # has_data：BG 区（0x00000..0x0FFFF）内容非零的单位
    has = set()
    for u in range(0, OBJ_BASE_UNIT):
        a = u * UNIT
        if any(vram[a:a + UNIT]):
            has.add(u)
    return occ, has


def nonzero_units(vram):
    return set(u for u in range(UNITS) if any(vram[u * UNIT:(u + 1) * UNIT]))


def runs_of(units_set):
    rs = []
    for t in sorted(units_set):
        if rs and rs[-1][1] == t - 1:
            rs[-1][1] = t
        else:
            rs.append([t, t])
    return [tuple(r) for r in rs]


def scan(root, max_frames, limit_scenes=None):
    stats = {
        "frames": {"origin": 0, "translated": 0},
        "scenes": set(),
        "ever_occ": {"origin": set(), "translated": set()},   # 任一帧占用过
        "ever_nz": {"origin": set(), "translated": set()},     # 任一帧内容非零过
        "never_occ_never_nz": {"origin": set(range(UNITS)),
                               "translated": set(range(UNITS))},
        # 每个 run 的「始终空闲」单位；用于区分「整个界面都不用」与「偶尔用」
        "run_free": defaultdict(set),
        "occ_frames": {"origin": defaultdict(int), "translated": defaultdict(int)},
        "nz_frames": {"origin": defaultdict(int), "translated": defaultdict(int)},
    }
    scenes = sorted(d for d in os.listdir(root) if os.path.isdir(os.path.join(root, d)))
    if limit_scenes:
        scenes = [s for s in scenes if s in limit_scenes]
    for scene in scenes:
        sd = os.path.join(root, scene)
        for stamp in sorted(os.listdir(sd)):
            rd = os.path.join(sd, stamp)
            if not os.path.isdir(rd):
                continue
            for side in ("origin", "translated"):
                d = os.path.join(rd, side)
                if not os.path.isdir(d):
                    continue
                nums = sorted(int(f[:3]) for f in os.listdir(d) if f.endswith(".vram.bin"))
                if not nums:
                    continue
                if len(nums) > max_frames:
                    pick = [nums[(i * len(nums)) // max_frames] for i in range(max_frames)]
                else:
                    pick = nums
                free_run = set(range(UNITS))
                used = False
                for n in pick:
                    try:
                        with open(os.path.join(d, "%03d.vram.bin" % n), "rb") as fh:
                            vram = fh.read()
                        with open(os.path.join(d, "%03d.io.bin" % n), "rb") as fh:
                            io = fh.read()
                    except OSError:
                        continue
                    if len(vram) < 0x18000 or len(io) < 16:
                        continue
                    used = True
                    stats["frames"][side] += 1
                    stats["scenes"].add(scene)
                    occ, _has = frame_units(vram, io)
                    nz = nonzero_units(vram)
                    stats["ever_occ"][side] |= occ
                    stats["ever_nz"][side] |= nz
                    free_run &= (set(range(UNITS)) - occ - nz)
                    for u in occ:
                        stats["occ_frames"][side][u] += 1
                    for u in nz:
                        stats["nz_frames"][side][u] += 1
                if used:
                    stats["run_free"][(scene, stamp, side)] = free_run
    for side in ("origin", "translated"):
        stats["never_occ_never_nz"][side] -= stats["ever_occ"][side] | stats["ever_nz"][side]
    return stats


def describe(u):
    """把 32B 单位下标换成可读地址与「charBase=0 视角的 tile 号」。"""
    return "0x%05X" % (u * UNIT)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("root")
    ap.add_argument("--max-frames", type=int, default=12)
    ap.add_argument("--scenes", nargs="*", default=None,
                    help="只统计这些场景（调试用）")
    ap.add_argument("--out")
    a = ap.parse_args()
    st = scan(a.root, a.max_frames, set(a.scenes) if a.scenes else None)
    print("统计帧数: origin %d, translated %d；涉及场景 %d 个"
          % (st["frames"]["origin"], st["frames"]["translated"], len(st["scenes"])))
    for side in ("origin", "translated"):
        total = st["frames"][side]
        clean = st["never_occ_never_nz"][side]
        print()
        print("=== %s：在全部 %d 帧里「从未被引用、也从未有数据」的单位共 %d 个 ===" % (side, total, len(clean)))
        for lo, hi in runs_of(clean):
            if hi - lo + 1 >= 4:
                print("   %s..%s  (%d 个单位, 即 %d 个 4bpp tile)"
                      % (describe(lo), describe(hi), hi - lo + 1, hi - lo + 1))
        # 偶尔被引用的单位：按出现帧数
        print("   —— 被引用过的单位 %d 个；其中出现在 >=90%% 帧的 %d 个，<10%% 帧的 %d 个"
              % (len(st["ever_occ"][side]),
                 sum(1 for u, c in st["occ_frames"][side].items() if c >= total * 0.9),
                 sum(1 for u, c in st["occ_frames"][side].items() if c < total * 0.1)))
    if a.out:
        out = {
            "frames": st["frames"],
            "scenes": sorted(st["scenes"]),
            "unit_bytes": UNIT,
            "origin": {"never_used": runs_of(st["never_occ_never_nz"]["origin"]),
                       "occ_frames": {str(u): c for u, c in st["occ_frames"]["origin"].items()},
                       "nz_frames": {str(u): c for u, c in st["nz_frames"]["origin"].items()}},
            "translated": {"never_used": runs_of(st["never_occ_never_nz"]["translated"]),
                           "occ_frames": {str(u): c for u, c in st["occ_frames"]["translated"].items()},
                           "nz_frames": {str(u): c for u, c in st["nz_frames"]["translated"].items()}},
            "run_free": {"%s|%s|%s" % k: runs_of(v) for k, v in st["run_free"].items()},
        }
        with open(a.out, "w", encoding="utf-8") as fh:
            json.dump(out, fh)
        print()
        print("已写出 %s" % a.out)


if __name__ == "__main__":
    main()
