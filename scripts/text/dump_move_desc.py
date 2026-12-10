#!/usr/bin/env python3
"""只读：把产物 ROM 的「招式说明」槽位解码成可读文本。

招式说明表在构建时被**重定位**（write.plan.json 的 tables 里 old_base 0x3923C0
→ new_base，stride 56→112），所以必须先读 write.plan.json 拿到新基址；
直接读旧基址只会看到未改动的日文原文。

用法：
    python scripts/text/dump_move_desc.py                       # 槽 280..282
    python scripts/text/dump_move_desc.py --slots 280 281
    python scripts/text/dump_move_desc.py --all --grep 哈欠
    python scripts/text/dump_move_desc.py --old                 # 读旧表（对照日文）
    python scripts/text/dump_move_desc.py --rom <path>

判据：
    - decoded 里出现字面反斜杠（'\\'）= 译文里的 "\\n"/"\\p" 未被解析成控制码
    - 出现 <F7> 之类的伪码 = 该槽不是合法文本（多为空槽/未写入）
"""
from __future__ import annotations

import argparse
import contextlib
import io
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src"))

MODULE = "招式说明"
OLD_BASE, OLD_STRIDE = 0x3923C0, 56


def decode(raw: bytes) -> str:
    with contextlib.redirect_stdout(io.StringIO()):
        from meowth.codec import decode_text

        return decode_text(raw)


def table_from_plan(plan_path: Path):
    plan = json.loads(plan_path.read_text("utf-8"))
    for t in plan.get("tables", []):
        if t.get("module") == MODULE:
            return int(t["new_base"], 16), int(t["new_stride"]), int(t["count"])
    raise SystemExit(f"{plan_path} 里没有 {MODULE} 表项")


def main(argv=None) -> int:
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace")
        except Exception:
            pass

    ap = argparse.ArgumentParser(description="只读 dump 招式说明槽")
    ap.add_argument("--rom", default=str(ROOT / "roms/outputs/POKEMON_RUBY_AXVJ00_translated.gba"))
    ap.add_argument("--plan", default=str(ROOT / "work/POKEMON_RUBY_AXVJ00/write.plan.json"))
    ap.add_argument("--slots", nargs="*", type=int, default=[280, 281, 282])
    ap.add_argument("--all", action="store_true")
    ap.add_argument("--grep", default=None)
    ap.add_argument("--old", action="store_true", help="读旧表（日文原文对照）")
    args = ap.parse_args(argv)

    if args.old:
        base, stride, count = OLD_BASE, OLD_STRIDE, 355
        src = "旧表（原版日文）"
    else:
        base, stride, count = table_from_plan(Path(args.plan))
        src = "新表（write.plan.json）"
    rom = Path(args.rom).read_bytes()
    print(f"ROM={args.rom}  表={src}  base=0x{base:06X} stride={stride} count={count}")

    slots = range(count) if args.all else args.slots
    bad = empty = shown = 0
    for idx in slots:
        off = base + idx * stride
        raw = rom[off:off + stride]
        if not raw or raw[0] == 0xFF:
            empty += 1
            continue
        i = raw.find(0xFF)
        raw = raw[: i + 1] if i >= 0 else raw
        text = decode(raw)
        if args.grep and args.grep not in text:
            continue
        shown += 1
        has_bs = "\\" in text
        if has_bs:
            bad += 1
        print(f"[{idx:3d}] off=0x{off:06X} len={len(raw):2d} "
              f"{'LITERAL-BACKSLASH' if has_bs else 'ok'}")
        print(f"       {text!r}")
        print(f"       {raw.hex(' ')}")
    if args.all:
        print(f"\n有内容槽 {shown} / 空槽 {empty} / 字面反斜杠槽 {bad}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
