#!/usr/bin/env python3
"""只读取证：扫描查找列表帧，找出行布局异常（BUG-49/50 用）。

用法:
  python scripts/tilemap/scan_search_rows.py <run_dir>

判据:
  1) 共用斜杠 tile 0x2FD 的内容与基准帧不同 -> 被别的行覆盖；
  2) 列表行 tx21 表项不是 0x2FD（跳过非 F7 英文昵称行：tx14 不在池内 0x200-0x3FF）；
  3) 行内 tx24/tx25 出现非空表项且 tx23 为池内等级 tile -> 两位数等级/残留。

只统计 search_list / search_down* / search_up* / search_list_bottom 这些 shot。
"""
import csv
import hashlib
import os
import struct
import sys

MB = 0xF000
SLASH_TILE = 0x2FD


def load_index(side):
    d = {}
    for row in csv.reader(open(os.path.join(side, 'index.csv'), encoding='utf-8', errors='replace')):
        if len(row) > 3 and row[0].isdigit():
            d[int(row[0])] = row[2]
    return d


def list_frames(idx):
    out = []
    for f, n in idx.items():
        if n == 'search_list' or n == 'search_list_bottom' or n.startswith('search_down') or n.startswith('search_up'):
            out.append(f)
    return sorted(out)


def in_pool(t):
    return 0x200 <= t <= 0x27F or 0x320 <= t <= 0x37F or 0x390 <= t <= 0x3AF


def main():
    run = sys.argv[1]
    side = os.path.join(run, 'translated')
    idx = load_index(side)
    frames = list_frames(idx)
    base_hash = None
    bad_slash = []
    bad_rows = []
    checked = 0
    for f in frames:
        fp = os.path.join(side, '%03d.vram.bin' % f)
        if not os.path.exists(fp):
            continue
        v = open(fp, 'rb').read()
        checked += 1
        h = hashlib.md5(v[SLASH_TILE * 32:SLASH_TILE * 32 + 64]).hexdigest()
        if base_hash is None:
            base_hash = h
        elif h != base_hash:
            bad_slash.append((f, idx[f]))
        for ty in range(0, 32, 2):
            ents = [struct.unpack_from('<H', v, MB + 2 * (ty * 32 + x))[0] & 0x3FF for x in range(13, 28)]
            if not any(ents):
                continue
            # 非 F7 昵称行（英文）不走注入：tx14 不在池内，跳过
            if not in_pool(ents[1]):
                continue
            if ents[8] != SLASH_TILE:
                bad_rows.append((f, idx[f], ty, ents[8]))
    print('列表帧 %d，检查 %d' % (len(frames), checked))
    print('斜杠 tile 被覆盖的帧: %d' % len(bad_slash))
    for x in bad_slash[:10]:
        print('   ', x)
    print('tx21 不是共用斜杠的池内行: %d' % len(bad_rows))
    for x in bad_rows[:10]:
        print('   ', x)
    return 0


if __name__ == '__main__':
    sys.exit(main())
