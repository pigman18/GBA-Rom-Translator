# -*- coding: utf-8 -*-
"""Set a national-dex seen/owned flag in a Gen3 Ruby save and fix checksums.

The in-game check requires four arrays to agree, otherwise
``GetSetPokedexFlag`` clears the bit again:

  SaveBlock2.pokedex.owned[bit]   (SB2 + 0x18 + 0x10)
  SaveBlock2.pokedex.seen[bit]    (SB2 + 0x18 + 0x44)
  SaveBlock1.dexSeen2[bit]        (SB1 + 0x938)
  SaveBlock1.dexSeen3[bit]        (SB1 + 0x3A8C)

SaveBlock1 is striped over sectors 1..4 with a 0xF80 payload per sector,
so offsets past 0xF80 must be mapped to (sector, payload offset), not written
into the raw logical concatenation.

Usage:
  python scripts/saves/set_dex_flags.py --base dex.sav --out bug53.sav \
      --species 386 --owned
  python scripts/saves/set_dex_flags.py --base dex.sav --out bug53.sav \
      --species 386 --seen-only

``--owned`` also sets seen (the game requires owned == seen).
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "bot" / "tools"))

from savedit import FLASH_1M, FOOTER, SECTOR, SIG, rebuild, sector_checksum  # noqa: E402

SB2_OFF = 0x0000
SB1_OFF = 0x1000
FILL = 0xF80
DEX_FLAGS_NO = 52
POKEDEX_OFF = 0x18
OWNED_OFF = POKEDEX_OFF + 0x10
SEEN_OFF = POKEDEX_OFF + 0x44
SB1_DEX_SEEN2 = 0x938
SB1_DEX_SEEN3 = 0x3A8C


def _set_logical(logical: bytearray, off: int, value: int) -> None:
    logical[off] = value


def _set_sb1_byte(logical: bytearray, sb1_off: int, value: int) -> int:
    """Write one SaveBlock1 payload byte, returning the touched sector id."""
    sid = 1 + sb1_off // FILL
    within = sb1_off % FILL
    logical[sid * SECTOR + within] = value
    return sid


def _get_sb1_byte(logical: bytes, sb1_off: int) -> int:
    sid = 1 + sb1_off // FILL
    within = sb1_off % FILL
    return logical[sid * SECTOR + within]


def _sid_all_phys(buf: bytes) -> dict[int, list[int]]:
    out: dict[int, list[int]] = {}
    for i in range(len(buf) // SECTOR):
        sec = buf[i * SECTOR:(i + 1) * SECTOR]
        if len(sec) < SECTOR:
            break
        if int.from_bytes(sec[FOOTER + 4:FOOTER + 8], "little") != SIG:
            continue
        sid = sec[FOOTER] | (sec[FOOTER + 1] << 8)
        if sid <= 31:
            out.setdefault(sid, []).append(i)
    return out


def writeback(buf: bytes, logical: bytearray, sids: set[int]) -> bytes:
    out = bytearray(buf[:FLASH_1M])
    phys = _sid_all_phys(buf)
    for sid in sids:
        src = logical[sid * SECTOR:sid * SECTOR + FILL]
        for p in phys.get(sid, []):
            base = p * SECTOR
            out[base:base + FILL] = src
            ck = sector_checksum(bytes(out[base:base + SECTOR]))
            out[base + FOOTER + 2] = ck & 0xFF
            out[base + FOOTER + 3] = (ck >> 8) & 0xFF
    if len(buf) > FLASH_1M:
        out += buf[FLASH_1M:]
    return bytes(out)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--species", type=int, required=True,
                    help="national dex number, 1..386")
    ap.add_argument("--owned", action="store_true")
    ap.add_argument("--seen-only", action="store_true")
    ap.add_argument("--national", action="store_true",
                    help="also force national mode + magic 0xDA")
    a = ap.parse_args()

    if not (1 <= a.species <= 386):
        raise SystemExit("species must be 1..386")
    if a.owned == a.seen_only:
        raise SystemExit("choose exactly one of --owned / --seen-only")

    buf = a.base.read_bytes()
    logical, _where = rebuild(buf)
    if not _where:
        raise SystemExit(f"{a.base} is not a valid Gen3 save")

    n = a.species - 1
    idx, bit = divmod(n, 8)
    if idx >= DEX_FLAGS_NO:
        raise SystemExit("bit index out of dex flag range")
    mask = 1 << bit

    if a.national:
        logical[SB2_OFF + POKEDEX_OFF + 0x01] = 1
        logical[SB2_OFF + POKEDEX_OFF + 0x02] = 0xDA

    logical[SB2_OFF + OWNED_OFF + idx] |= mask if a.owned else 0
    logical[SB2_OFF + SEEN_OFF + idx] |= mask
    sids = {0}
    sids.add(_set_sb1_byte(logical, SB1_DEX_SEEN2 + idx,
                           _get_sb1_byte(logical, SB1_DEX_SEEN2 + idx) | mask))
    sids.add(_set_sb1_byte(logical, SB1_DEX_SEEN3 + idx,
                           _get_sb1_byte(logical, SB1_DEX_SEEN3 + idx) | mask))

    out = writeback(buf, logical, sids)
    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_bytes(out)

    # Verify from the written file.
    logical2, _ = rebuild(out)
    owned = bool(logical2[SB2_OFF + OWNED_OFF + idx] & mask)
    seen = bool(logical2[SB2_OFF + SEEN_OFF + idx] & mask)
    seen2 = bool(_get_sb1_byte(logical2, SB1_DEX_SEEN2 + idx) & mask)
    seen3 = bool(_get_sb1_byte(logical2, SB1_DEX_SEEN3 + idx) & mask)
    print(f"{a.out}  species={a.species} owned={owned} seen={seen} "
          f"dexSeen2={seen2} dexSeen3={seen3} sectors={sorted(sids)}")
    if a.owned and not (owned and seen and seen2 and seen3):
        raise SystemExit("verify failed: owned/seen arrays do not all agree")
    if not a.owned and not (seen and seen2 and seen3):
        raise SystemExit("verify failed: seen arrays do not all agree")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
