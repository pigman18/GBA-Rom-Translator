#!/usr/bin/env python3
"""预渲染日文字模 OCR（模板匹配，演示 / 辅助标注）。

为什么不用 Tesseract
--------------------
这些图是 8x16 / 12x9 的像素字，不是扫描文档。通用 OCR 对 8px 笔画几乎无能为力；
但同一套预渲染字库在不同 UI 配色下**字形完全一致**（已实测：同字跨 tileset
的 1-bit 墨迹 mask 逐像素相同）。所以正确做法是先从已确认的 preset 建模板库，
再对目标图逐字做 Hamming 距离匹配。

用法::

    # 用除目标外的所有 preset 建库，识别目标
    python scripts/tiles/ocr_prerendered.py \
        --config configs/POKEMON_RUBY_AXVJ00/translate/prerendered.json \
        --target strip_3b9434_136_54_128x16_d259

    # 只从指定 preset 建库
    python scripts/tiles/ocr_prerendered.py --atlas strip_3ba2dc_0_33_96x32_3ec2 \
        --target strip_3b9434_136_54_128x16_d259

输出每个字的 top-3 候选和距离；距离 0 表示模板库里有一模一样的字。

配置里的 entry 可写 ``"verified": false``：这种条目**不参与建库**。
固定 8px 字距的对齐模型并非对所有行都成立（实测 ``きあいパンチ`` 那一行
的「パ」在像素上占了两个格子，行尾只剩「ン」），用它建库会把别的字
标错，所以默认只信人工确认过的条目。
"""
from __future__ import annotations

import argparse
import json
from collections import defaultdict
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]


def hex_rgb(s: str) -> tuple[int, int, int]:
    s = s.lstrip("#")
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))


def load_png(cfg: dict, entry: dict):
    return Image.open(ROOT / cfg["tiles_dir"] / entry["png"]).convert("RGB")


def glyph_mask(im, x: int, y: int, w: int, h: int,
               ink: tuple, shadow: tuple) -> tuple[bool, ...]:
    px = im.load()
    out = []
    for yy in range(y, y + h):
        for xx in range(x, x + w):
            out.append(px[xx, yy] in (ink, shadow))
    return tuple(out)


def region_colors(im, x: int, y: int, w: int, h: int,
                  reg: dict) -> tuple[tuple, tuple]:
    if reg.get("ink") and reg.get("shadow"):
        return hex_rgb(reg["ink"]), hex_rgb(reg["shadow"])
    from collections import Counter
    px = im.load()
    cnt = Counter(px[xx, yy] for yy in range(y, y + h) for xx in range(x, x + w))
    bg = cnt.most_common(1)[0][0]
    cand = [c for c, n in cnt.items() if c != bg and n >= 3]
    if len(cand) < 2:
        cand = [c for c, n in cnt.items() if c != bg]
    # 简化：取离背景最远的两个；方向由调用方写死更稳
    cand.sort(key=lambda c: sum(abs(a - b) for a, b in zip(c, bg)), reverse=True)
    if len(cand) < 2:
        return cand[0], cand[0]
    return cand[0], cand[1]


def build_atlas(cfg: dict, entries: list[dict], skip_target: str) -> dict:
    """key=(glyph_w,glyph_h) -> list[(char, mask, source_id)]

    只收 ``verified`` 不为 false 的条目；对齐模型不成立的行会把字典标错。
    """
    atlas: dict[tuple[int, int], list[tuple[str, tuple, str]]] = defaultdict(list)
    for entry in entries:
        if entry["id"] == skip_target:
            continue
        if entry.get("verified") is False:
            continue
        im = load_png(cfg, entry)
        for reg in entry["regions"]:
            text = reg.get("text")
            if not text:
                continue
            x, y = int(reg["x"]), int(reg["y"])
            pitch = int(reg.get("pitch", 8))
            gh = int(reg.get("glyph_h", 16))
            gw = int(reg.get("glyph_w", 8))
            ink, shadow = region_colors(im, x, y, len(text) * pitch, gh, reg)
            for i, ch in enumerate(text):
                gx = x + i * pitch
                m = glyph_mask(im, gx, y, gw, gh, ink, shadow)
                if any(m):
                    atlas[(gw, gh)].append((ch, m, entry["id"]))
    return atlas


def ocr_entry(cfg: dict, entry: dict, atlas: dict) -> list[dict]:
    im = load_png(cfg, entry)
    results = []
    for reg in entry["regions"]:
        text = reg.get("text") or ""
        x, y = int(reg["x"]), int(reg["y"])
        pitch = int(reg.get("pitch", 8))
        gh = int(reg.get("glyph_h", 16))
        gw = int(reg.get("glyph_w", 8))
        ink, shadow = region_colors(im, x, y, len(text) * pitch, gh, reg)
        n = len(text)
        pred = []
        for i in range(n):
            gx = x + i * pitch
            m = glyph_mask(im, gx, y, gw, gh, ink, shadow)
            cands = []
            for ch, am, src in atlas.get((gw, gh), []):
                d = sum(a != b for a, b in zip(m, am))
                cands.append((d, ch, src))
            cands.sort(key=lambda t: (t[0], t[1]))
            pred.append({
                "i": i, "actual": text[i],
                "top": cands[:3],
            })
        results.append({"region": reg, "pred": pred})
    return results


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", default=str(ROOT / "configs/POKEMON_RUBY_AXVJ00/translate/prerendered.json"))
    ap.add_argument("--target", required=True)
    ap.add_argument("--atlas", action="append", default=None, help="只用这些 preset 建库；默认全部")
    ap.add_argument("--max-dist", type=int, default=8,
                    help="best 距离超过该值就报 UNKNOWN（逐字像素数 8x16=128）")
    args = ap.parse_args()

    cfg = json.loads(Path(args.config).read_text(encoding="utf-8"))
    entries = cfg["entries"]
    target = next((e for e in entries if e["id"] == args.target), None)
    if target is None:
        raise SystemExit(f"找不到 target: {args.target}")

    if args.atlas:
        wanted = set(args.atlas)
        atlas_entries = [e for e in entries if e["id"] in wanted]
    else:
        atlas_entries = entries

    atlas = build_atlas(cfg, atlas_entries, skip_target=args.target)
    print(f"atlas: {sum(len(v) for v in atlas.values())} glyphs, "
          f"sizes={ {k: len(v) for k, v in atlas.items()} }")
    results = ocr_entry(cfg, target, atlas)
    for r in results:
        print(f"\nregion {r['region']['text']!r} x={r['region']['x']} y={r['region']['y']}")
        ok = 0
        for p in r["pred"]:
            top = ", ".join(f"{ch}(d={d})" for d, ch, _src in p["top"])
            if not p["top"] or p["top"][0][0] > args.max_dist:
                mark = "UNKNOWN"
            else:
                best_d = p["top"][0][0]
                tied = {ch for d, ch, _s in p["top"] if d == best_d}
                if p["top"][0][1] == p["actual"]:
                    mark = "OK" + (" (tie)" if len(tied) > 1 else "")
                    ok += 1
                elif len(tied) > 1:
                    mark = "AMBIGUOUS"
                else:
                    mark = "??"
            print(f"  {p['i']}: actual={p['actual']!r}  top3={top}  {mark}")
        print(f"  -> {ok}/{len(r['pred'])} exact (max_dist={args.max_dist})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
