#!/usr/bin/env python3
"""Extract one texts.json module from the origin ROM and merge entries back.

The product pipeline loads ``translate/texts.json`` directly (no ROM
re-extract), so newly declared modules need their corpus entries appended
explicitly. This helper runs ``meowth.tables.extract_module`` for a module
that already exists in ``texts.json``'s ``modules`` object and appends any
missing entries (id-deduped) to the same file.

Usage (repo root):
    python scripts/textdata/add_module_entries.py \
        --game POKEMON_RUBY_AXVJ00 --module 地标名 \
        [--rom roms/origin/POKEMON_RUBY_AXVJ00.gba]
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src"))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--game", required=True)
    ap.add_argument("--module", required=True)
    ap.add_argument("--rom", default=None)
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    from meowth.config_loader import set_active_game_id, texts_json_path

    set_active_game_id(args.game)

    path = texts_json_path(args.game)
    doc = json.loads(path.read_text(encoding="utf-8"))
    modules = doc.get("modules") or {}
    if args.module not in modules:
        print(f"[ERR] module {args.module!r} not in {path}", file=sys.stderr)
        return 2

    rom_path = Path(args.rom) if args.rom else ROOT / "roms" / "origin" / f"{args.game}.gba"
    if not rom_path.is_file():
        print(f"[ERR] ROM not found: {rom_path}", file=sys.stderr)
        return 2
    rom = rom_path.read_bytes()

    from meowth.tables import extract_module

    fresh = extract_module(rom, args.module)
    if not fresh:
        print(f"[ERR] module {args.module!r} extracted 0 entries", file=sys.stderr)
        return 3

    entries = doc.get("entries") or []
    seen = {str(e.get("id") or "") for e in entries if e.get("id")}
    added = 0
    for e in fresh:
        eid = str(e.get("id") or "")
        if eid and eid in seen:
            continue
        entries.append(e)
        if eid:
            seen.add(eid)
        added += 1

    doc["entries"] = entries
    doc["count"] = len(entries)
    print(f"module={args.module} extracted={len(fresh)} added={added} total={len(entries)}")
    if args.dry_run:
        for e in fresh[:5]:
            print(" ", e.get("address"), repr(e.get("original")))
        return 0

    path.write_text(json.dumps(doc, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"wrote {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
