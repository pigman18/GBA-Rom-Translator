#!/usr/bin/env python3
"""只读：在 texts_translated.json 里查条目并显示不可见字符（真换行 vs 字面 \\n）。

用法：
    python scripts/text/inspect_entries.py 605 1276
    python scripts/text/inspect_entries.py --grep ねむけ
    python scripts/text/inspect_entries.py --grep あくび --json work/POKEMON_RUBY_AXVJ00/translate.build.json

为什么需要：
    texts_translated.json 里同一个「换行」可能写成真换行 U+000A，也可能写成
    两个字符反斜杠+n。两者在终端里看起来一样，只有逐字符 dump 才能分辨。
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT = ROOT / "configs/POKEMON_RUBY_AXVJ00/translate/texts_translated.json"


def show(s) -> str:
    if not isinstance(s, str):
        return repr(s)
    out = []
    for ch in s:
        o = ord(ch)
        if ch == "\n":
            out.append("<LF>")
        elif ch == "\\":
            out.append("<BS>")
        elif o < 0x20:
            out.append(f"<{o:02X}>")
        else:
            out.append(ch)
    return "".join(out)


def main(argv=None) -> int:
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace")
        except Exception:
            pass

    ap = argparse.ArgumentParser(description="只读检查翻译条目不可见字符")
    ap.add_argument("indices", nargs="*", type=int)
    ap.add_argument("--grep", default=None, help="原文或译文含该子串")
    ap.add_argument("--json", default=str(DEFAULT))
    args = ap.parse_args(argv)

    data = json.loads(Path(args.json).read_text("utf-8"))
    entries = data if isinstance(data, list) else data.get("entries", [])

    if args.indices:
        targets = [(i, entries[i]) for i in args.indices if 0 <= i < len(entries)]
    elif args.grep:
        targets = [(i, e) for i, e in enumerate(entries)
                   if args.grep in str(e.get("original", "")) or args.grep in str(e.get("translated", ""))]
    else:
        print("需要 indices 或 --grep", file=sys.stderr)
        return 2

    for i, e in targets:
        print(f"=== [{i}] status={e.get('status')} addr={e.get('address', '-')} ===")
        print(f"  orig : {show(e.get('original'))}")
        print(f"  trans: {show(e.get('translated'))}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
