#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""vram_headroom.py — 只读取证：统计 BG 图块（char block）的硬件事实占用。

回答一个问题：某个 char block 里，哪些 tile 正被「启用的 BG tilemap」引用、
哪些地址其实是 BG tilemap（screen base）自身、剩下多少没被任何东西引用。

用法：
    python scripts/tilemap/vram_headroom.py <run_dir> [--side translated|origin|all]
                                            [--frame N ...] [--block 0] [--summary]
    python scripts/tilemap/vram_headroom.py <bot_root> --scan          # 递归找全部 run

<run_dir> 形如 work/<gameId>/bot/<scene>/<stamp>/，其下有 origin/ translated/。
每帧需要 NNN.vram.bin + NNN.io.bin + NNN.oam.bin（bot 的 api.shot 才有）。
--scan 模式对每个 run 只取最后一帧，按「charblock + tile 区间」汇总占用者，
用来判断把文字 tile 上限从 0x1F0 放宽会不会撞到别的界面。

口径（全部按 io.bin 的寄存器现读，不写死）：
    charBase  = BGxCNT bit2-3   × 0x4000
    screenBase= BGxCNT bit8-12  × 0x800 ；尺寸 bit14-15 → 1/2/4 个 0x800 块
    4bpp（bit7=0）一个 char block 512 tile；8bpp 256 tile
    OBJ：tile 区 0x06010000，按 32 tile 一行递增，8bpp/仿射未计入 tile 数量差异
只读，不写任何文件（除非给 --out 指定 json）。
"""
import argparse
import json
import os
import struct
import sys
from collections import defaultdict

BLOCK_BYTES = 0x4000
MAP_BYTES = 0x800
SIZE_BLOCKS = {0: 1, 1: 2, 2: 2, 3: 4}


def read_bg_regs(io):
    """返回 (dispcnt, [(bg, cnt, charblock, map_off, map_blocks)])，只含启用的 BG。"""
    dispcnt = struct.unpack_from("<H", io, 0)[0]
    out = []
    for bg in range(4):
        cnt = struct.unpack_from("<H", io, 8 + 2 * bg)[0]
        if not dispcnt & (1 << (8 + bg)):
            continue
        cb = (cnt >> 2) & 3
        sb = (cnt >> 8) & 0x1F
        out.append((bg, cnt, cb, sb * MAP_BYTES, SIZE_BLOCKS[(cnt >> 14) & 3]))
    return dispcnt, out


def bg_refs(vram, map_off, blocks):
    """该 BG tilemap 引用的 tile 号集合（0..1023，按其 char block 解释）。"""
    used = set()
    for blk in range(blocks):
        base = map_off + blk * MAP_BYTES
        for k in range(1024):
            used.add(struct.unpack_from("<H", vram, base + 2 * k)[0] & 0x3FF)
    return used


def obj_tiles(oam):
    """OBJ 引用的全局 tile 序号（32B 为单位，OBJ 区从 0x10000 起 = 2048）。"""
    used = set()
    for i in range(128):
        attr0, attr1, attr2 = struct.unpack_from("<HHH", oam, i * 8)
        if attr1 & 3 or attr0 & 0x200:      # 仿射 / 8bpp 不展开
            continue
        w = (1, 2, 1, 4)[(attr1 >> 14) & 3]
        h = (1, 2, 4, 4)[(attr1 >> 14) & 3]
        for dy in range(h):
            for dx in range(w):
                used.add(2048 + (attr2 & 0x3FF) + dy * 32 + dx)
    return used


def frame_files(side_dir, n):
    f = {k: os.path.join(side_dir, "%03d.%s.bin" % (n, k))
         for k in ("vram", "io", "oam")}
    if not all(os.path.exists(p) for p in f.values()):
        return None
    with open(f["vram"], "rb") as fh:
        vram = fh.read()
    with open(f["io"], "rb") as fh:
        io = fh.read()
    with open(f["oam"], " rb".strip()) as fh:
        oam = fh.read()
    return vram, io, oam


def analyse(vram, io, oam):
    """返回 {charblock: {...}}，含 map 区、被引用 tile、未被引用区间。"""
    dispcnt, bgs = read_bg_regs(io)
    obj = obj_tiles(oam)
    map_ranges = [(cb, m) for (_bg, _c, cb, m, _n) in bgs for m in [m]]
    map_tiles = set()
    for _bg, _cnt, _cb, m, n in bgs:
        first = m // 32
        map_tiles.update(range(first, first + n * MAP_BYTES // 32))
    out = {}
    for cb in range(4):
        base_tile = cb * 512
        cap = 512
        bpps = [8 if cnt & 0x80 else 4 for (_b, cnt, c, _m, _n) in bgs if c == cb]
        bpp = bpps[0] if bpps else 4
        if bpp == 8:
            cap = 256
        refs = set()
        owners = defaultdict(set)
        for bg, cnt, c, m, n in bgs:
            if c != cb:
                continue
            for t in bg_refs(vram, m, n):
                if t < (256 if cnt & 0x80 else 512):
                    refs.add(t)
                    owners[t].add("BG%d" % bg)
        in_map = set()
        for _b, _c, _cb, m, n in bgs:
            first = m // 32
            for g in range(first, first + n * MAP_BYTES // 32):
                if base_tile <= g < base_tile + 512:
                    in_map.add(g - base_tile)
        # 本 char block 内被 OBJ 区覆盖的部分：charblock 2/3 与 OBJ 低半区重叠
        obj_here = set(g - base_tile for g in obj if base_tile <= g < base_tile + 512)
        free = [t for t in range(cap) if t not in refs and t not in in_map
                and t not in obj_here]
        # 注意：tile 索引只到 charBase+32KB，BG 索引不到 OBJ VRAM(0x06010000)。
        # char block 2/3 的地址与 OBJ 区重叠，那里有数据时不能当空闲。
        nonzero = set(t for t in range(cap)
                      if any(vram[cb * BLOCK_BYTES + 32 * t:
                                 cb * BLOCK_BYTES + 32 * t + 32]))
        runs = []
        for t in free:
            if runs and runs[-1][1] == t - 1:
                runs[-1][1] = t
            else:
                runs.append([t, t])
        runs = [tuple(r) for r in runs]
        blank = [t for t in free if t not in nonzero]
        bruns = []
        for t in blank:
            if bruns and bruns[-1][1] == t - 1:
                bruns[-1][1] = t
            else:
                bruns.append([t, t])
        bruns = [tuple(r) for r in bruns]
        out[cb] = {
            "bpp": bpp, "cap": cap, "map_tiles": sorted(in_map),
            "refs": sorted(refs), "obj": sorted(obj_here),
            "owners": {t: sorted(v) for t, v in owners.items()},
            "free_runs": runs, "free_total": sum(b - a + 1 for a, b in runs),
            "free_max": max((b - a + 1 for a, b in runs), default=0),
            "nonzero": len(nonzero),
            "blank_runs": bruns, "blank_total": sum(b - a + 1 for a, b in bruns),
            "blank_max": max((b - a + 1 for a, b in bruns), default=0),
        }
    return out


def print_frame(res, block, dispcnt):
    b = res[block]
    print("char block %d (%dbpp, 容量 %d tile)" % (block, b["bpp"], b["cap"]))
    mt = b["map_tiles"]
    if mt:
        # 压缩成区间
        rs = []
        for t in mt:
            if rs and rs[-1][1] == t - 1:
                rs[-1][1] = t
            else:
                rs.append([t, t])
        print("  BG tilemap 自身占用(不可作字模): " +
              " ".join("%03X-%03X" % tuple(r) for r in rs))
    if b["obj"]:
        print("  OBJ tile 覆盖: %d 个" % len(b["obj"]))
    print("  被引用 tile: %d 个" % len(b["refs"]))
    print("  未引用且非 map: 合计 %d，最大连续 %d  （其中 VRAM 内容非零 %d 个）"
          % (b["free_total"], b["free_max"],
             b["free_total"] - b["blank_total"]))
    print("  未引用 + 非 map + VRAM 全 0: 合计 %d，最大连续 %d"
          % (b["blank_total"], b["blank_max"]))
    for a, e in b["free_runs"]:
        if e - a + 1 >= 8:
            print("    %03X..%03X  (%d)%s" % (a, e, e - a + 1,
                  "" if (a, e) in b["blank_runs"] else "  含非零数据"))


def scan_bot_root(root, out_path):
    rows = []
    for dirpath, dirnames, filenames in os.walk(root):
        if "manifest.json" not in filenames:
            continue
        dirnames[:] = [d for d in dirnames if d in ("origin", "translated")]
        rel = os.path.relpath(dirpath, root)
        for side in dirnames:
            sd = os.path.join(dirpath, side)
            frames = sorted(int(f[:3]) for f in os.listdir(sd)
                            if f.endswith(".vram.bin"))
            if not frames:
                continue
            n = frames[-1]
            got = frame_files(sd, n)
            if not got:
                continue
            vram, io, oam = got
            try:
                res = analyse(vram, io, oam)
            except Exception as exc:                     # noqa: BLE001
                print("skip %s/%s: %s" % (rel, side, exc), file=sys.stderr)
                continue
            for cb, b in res.items():
                for t in b["refs"]:
                    if t >= 0x1F0:
                        rows.append({"run": rel, "side": side, "frame": n,
                                     "charblock": cb, "tile": t,
                                     "owners": b["owners"].get(t, [])})
            if side == "translated":
                for cb, b in res.items():
                    if b["bpp"] == 4:
                        rows.append({"run": rel, "side": side, "frame": n,
                                     "charblock": cb, "tile": None,
                                     "free_total": b["free_total"],
                                     "free_max": b["free_max"]})
    if out_path:
        with open(out_path, "w", encoding="utf-8") as fh:
            json.dump(rows, fh, ensure_ascii=False)
    return rows


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("path")
    ap.add_argument("--side", default="all")
    ap.add_argument("--frame", type=int, nargs="*")
    ap.add_argument("--block", type=int, default=None)
    ap.add_argument("--scan", action="store_true")
    ap.add_argument("--out")
    a = ap.parse_args()
    if a.scan:
        rows = scan_bot_root(a.path, a.out)
        hit = [r for r in rows if r.get("tile") is not None]
        print("帧数(含汇总行): %d ；>= 0x1F0 被引用的记录: %d" % (len(rows), len(hit)))
        by = defaultdict(int)
        for r in hit:
            by[(r["charblock"], tuple(r["owners"]))] += 1
        for k, v in sorted(by.items()):
            print("  charblock %d 被 %s 引用 >=0x1F0: %d 处" % (k[0], ",".join(k[1]), v))
        return
    sides = ["translated", "origin"] if a.side == "all" else [a.side]
    for side in sides:
        sd = os.path.join(a.path, side)
        if not os.path.isdir(sd):
            continue
        frames = a.frame or sorted(int(f[:3]) for f in os.listdir(sd)
                                   if f.endswith(".vram.bin"))[-1:]
        for n in frames:
            got = frame_files(sd, n)
            if not got:
                print("缺 dump: %s/%03d" % (side, n))
                continue
            vram, io, oam = got
            dispcnt, _ = read_bg_regs(io)
            res = analyse(vram, io, oam)
            print("[%s 帧 %03d] DISPCNT=%04X" % (side, n, dispcnt))
            for cb in ([a.block] if a.block is not None else sorted(res)):
                print_frame(res, cb, dispcnt)


if __name__ == "__main__":
    main()
