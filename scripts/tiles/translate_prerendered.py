#!/usr/bin/env python3
"""预渲染日文 UI 图 → 中文图（tile 级、保色、保尺寸）。

用法::

    python scripts/tiles/translate_prerendered.py \
        --config configs/POKEMON_RUBY_AXVJ00/translate/prerendered.json

    # 只处理一条
    python scripts/tiles/translate_prerendered.py --only strip_3b9434_136_54_128x16_d259

输入配置里每条 region 给出：原日文、中文、文字框左上角、字距、字高。
脚本做四件事：

1. 从 region 里自动找主墨 / 阴影色（也可在配置里写死）；
2. 用同一行非文字像素的众数做背景，只回填主墨/阴影像素；
3. 中文用游戏现有 BDF 字库渲染（大字号 normal.bdf / 小字号 small.bdf）；
4. 按原图尺寸输出到 ``out_dir/<id>.png``，并生成对比图。

刻意不做的事：

- 不做 RGB 修补 / 模糊 / 重绘整块背景。只改字素像素，图标、边框、英文按键保持原样。
- 不直接写 ROM。输出 PNG 仍走 ``tiles_patcher import``，保留原有压缩/指针/调色板流程。
"""
from __future__ import annotations

import argparse
import json
from collections import Counter
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_NORMAL = ROOT / "configs/POKEMON_RUBY_AXVJ00/fonts/normal.bdf"
DEFAULT_SMALL = ROOT / "configs/POKEMON_RUBY_AXVJ00/fonts/small.bdf"


# ─────────────────────────────────────────────
# BDF
# ─────────────────────────────────────────────
def parse_bdf(path: Path) -> dict[int, dict]:
    glyphs: dict[int, dict] = {}
    cur = None
    in_bitmap = False
    for raw in path.read_text(encoding="latin-1").splitlines():
        line = raw.strip()
        if not line:
            continue
        if line.startswith("STARTCHAR"):
            cur = {"enc": None, "bbx": (16, 16, 0, 0), "rows": []}
        elif cur is None:
            continue
        elif line.startswith("ENCODING"):
            cur["enc"] = int(line.split()[1])
        elif line.startswith("BBX"):
            w, h, xo, yo = (int(v) for v in line.split()[1:5])
            cur["bbx"] = (w, h, xo, yo)
        elif line == "BITMAP":
            in_bitmap = True
        elif line == "ENDCHAR":
            in_bitmap = False
            if cur["enc"] is not None and cur["enc"] >= 0:
                glyphs[cur["enc"]] = cur
            cur = None
        elif in_bitmap and cur is not None:
            cur["rows"].append(line)
    return glyphs


def glyph_mask(g: dict) -> list[list[bool]]:
    w, h, xo, _yo = g["bbx"]
    mask = [[False] * 16 for _ in range(16)]
    for ry, hexline in enumerate(g["rows"]):
        if ry >= h:
            break
        data = bytes.fromhex(hexline)
        for x in range(w):
            if x >> 3 >= len(data):
                break
            if data[x >> 3] & (0x80 >> (x & 7)):
                gx = x + xo
                gy = ry if h == 16 else ry + max(0, 16 - h)
                if 0 <= gx < 16 and 0 <= gy < 16:
                    mask[gy][gx] = True
    return mask


# ─────────────────────────────────────────────
# 颜色 / 背景
# ─────────────────────────────────────────────
def hex_rgb(s: str) -> tuple[int, int, int]:
    s = s.lstrip("#")
    return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))


def rgb_hex(c: tuple[int, int, int]) -> str:
    return "".join(f"{v:02X}" for v in c)


def lum(c: tuple[int, int, int]) -> float:
    return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]


def orient_ink_shadow(px, x: int, y: int, w: int, h: int,
                      a: tuple, b: tuple) -> tuple[tuple, tuple]:
    """判断 a/b 谁是主墨、谁是右下阴影。

    日文字模的阴影固定在主墨右下 1px。两种指派各算一次一致性：
    主墨像素的 (x+1,y+1) 是阴影、阴影像素的 (x-1,y-1) 是主墨。
    """
    def score(ink: tuple, shadow: tuple) -> int:
        s = 0
        for yy in range(y, y + h):
            for xx in range(x, x + w):
                c = px[xx, yy]
                if c == ink and xx + 1 < x + w and yy + 1 < y + h:
                    if px[xx + 1, yy + 1] == shadow:
                        s += 1
                elif c == shadow and xx > x and yy > y:
                    if px[xx - 1, yy - 1] == ink:
                        s += 1
        return s

    return (a, b) if score(a, b) >= score(b, a) else (b, a)


def detect_colors(px, x: int, y: int, w: int, h: int) -> tuple[tuple, tuple, tuple]:
    """返回 (bg, ink, shadow)。"""
    cnt = Counter(px[xx, yy] for yy in range(y, y + h) for xx in range(x, x + w))
    bg = cnt.most_common(1)[0][0]
    cand = [c for c, n in cnt.items() if c != bg and n >= 3]
    if len(cand) < 2:
        cand = [c for c, n in cnt.items() if c != bg]
    cand.sort(key=lambda c: abs(lum(c) - lum(bg)), reverse=True)
    if len(cand) < 2:
        ink = cand[0]
        return bg, ink, tuple(max(0, v - 64) for v in ink)
    ink, shadow = orient_ink_shadow(px, x, y, w, h, cand[0], cand[1])
    return bg, ink, shadow


def row_backgrounds(px, x: int, y: int, w: int, h: int,
                    ink: tuple, shadow: tuple, fallback: tuple) -> list[tuple]:
    """每行的背景：region 内非主墨/阴影像素的众数；没有则回退。"""
    out = []
    for yy in range(y, y + h):
        cnt = Counter(
            px[xx, yy] for xx in range(x, x + w)
            if px[xx, yy] not in (ink, shadow)
        )
        out.append(cnt.most_common(1)[0][0] if cnt else fallback)
    return out


# ─────────────────────────────────────────────
# 渲染
# ─────────────────────────────────────────────
def pick_layout(zh: str, max_w: int, glyph_h: int) -> tuple[Path, int, int]:
    """返回 (bdf, advance, y_off)。y_off 让中文墨迹对齐原日文墨迹。"""
    normal_adv, small_adv = 12, 10
    n = max(1, len(zh))
    if glyph_h >= 14:
        # 字少时把原文字宽度摊开一点，避免汉字 11px 墨迹 + 1px 阴影
        # 在 11px advance 下互相压住；上限 14px。
        if max_w // n >= normal_adv:
            return DEFAULT_NORMAL, min(14, max_w // n), 0
        if len(zh) * 11 <= max_w:
            return DEFAULT_NORMAL, 11, 0
        if len(zh) * small_adv <= max_w:
            return DEFAULT_SMALL, small_adv, 0
        return DEFAULT_NORMAL, max(8, max_w // n), 0
    # 小字：原墨迹约 y+5..y+12，small.bdf 墨迹 y=6..14
    if max_w // n >= small_adv:
        return DEFAULT_SMALL, min(12, max_w // n), -6
    return DEFAULT_SMALL, max(7, max_w // n), -6


def draw_zh(px, x: int, y: int, zh: str, max_w: int, glyph_h: int,
            ink: tuple, shadow: tuple, image_w: int, image_h: int,
            align: str = "left") -> tuple[int, int]:
    bdf, adv, y_off = pick_layout(zh, max_w, glyph_h)
    glyphs = parse_bdf(bdf)
    width = len(zh) * adv
    if align == "center" and width < max_w:
        x += (max_w - width) // 2
    for i, ch in enumerate(zh):
        g = glyphs.get(ord(ch))
        if g is None:
            raise SystemExit(f"{bdf.name} 里没有 {ch!r} (U+{ord(ch):04X})")
        mask = glyph_mask(g)
        gx = x + i * adv
        gy = y + y_off
        for yy in range(16):
            for xx in range(16):
                if not mask[yy][xx]:
                    continue
                for dx, dy, col in ((1, 1, shadow), (0, 0, ink)):
                    tx, ty = gx + xx + dx, gy + yy + dy
                    if 0 <= tx < image_w and 0 <= ty < image_h:
                        px[tx, ty] = col
    return adv, width


# ─────────────────────────────────────────────
# 主流程
# ─────────────────────────────────────────────
def process_entry(entry: dict, cfg: dict, out_dir: Path) -> dict:
    tiles_dir = ROOT / cfg["tiles_dir"]
    png = tiles_dir / entry["png"]
    # 保留 alpha：OAM 精灵有透明区，直接 convert("RGB") 会把透明像素的
    # RGB 残值（如 144,248,248 青）当实色留下，导出后整片变色。
    img_rgba = Image.open(png).convert("RGBA")
    alpha = img_rgba.split()[3]
    img = img_rgba.convert("RGB")
    px = img.load()
    w, h = img.size

    global_bg = img.getcolors(maxcolors=1 << 24)
    global_bg = max(global_bg, key=lambda t: t[0])[1]
    report = {"id": entry["id"], "png": str(png), "regions": []}

    for reg in entry["regions"]:
        text = reg["text"]
        zh = reg["zh"]
        x, y = int(reg["x"]), int(reg["y"])
        pitch = int(reg.get("pitch", 8))
        glyph_h = int(reg.get("glyph_h", 16))
        glyph_w = int(reg.get("glyph_w", 8))
        max_w = int(reg.get("max_w", len(text) * pitch))

        bg_det, ink_det, shadow_det = detect_colors(px, x, y, max_w, glyph_h)
        ink = hex_rgb(reg["ink"]) if reg.get("ink") else ink_det
        shadow = hex_rgb(reg["shadow"]) if reg.get("shadow") else shadow_det
        bg = hex_rgb(reg["bg"]) if reg.get("bg") else bg_det
        if ink == shadow:
            shadow = tuple(max(0, v - 64) for v in ink)

        row_bg = row_backgrounds(px, x, y, max_w, glyph_h, ink, shadow, bg)

        erased = 0
        erase_all = bool(reg.get("erase_all"))
        for i in range(len(text)):
            gx = x + i * pitch
            for yy in range(y, min(y + glyph_h, h)):
                for xx in range(gx, min(gx + glyph_w, w)):
                    hit = px[xx, yy] != row_bg[yy - y] if erase_all else px[xx, yy] in (ink, shadow)
                    if hit:
                        px[xx, yy] = row_bg[yy - y]
                        erased += 1

        adv, zh_w = draw_zh(
            px, x, y, zh, max_w, glyph_h, ink, shadow, w, h,
            align=reg.get("align", "center"),
        )
        report["regions"].append({
            "text": text, "zh": zh,
            "x": x, "y": y, "pitch": pitch, "glyph_h": glyph_h,
            "ink": rgb_hex(ink), "shadow": rgb_hex(shadow), "bg": rgb_hex(bg),
            "erased_px": erased, "zh_adv": adv, "zh_w": zh_w, "max_w": max_w,
        })

    out_dir.mkdir(parents=True, exist_ok=True)
    out_path = out_dir / f"{entry['id']}.png"
    img.putalpha(alpha)
    img.save(out_path)
    report["out"] = str(out_path)
    return report


def build_contact_sheet(results: list[dict], out_dir: Path) -> Path:
    rows = []
    for r in results:
        src = Path(r["png"])
        dst = Path(r["out"])
        a = Image.open(src).convert("RGB")
        b = Image.open(dst).convert("RGB")
        rows.append((r["id"], a, b))
    scale = 4
    width = max(a.width for _, a, _ in rows) * scale + 380
    height = sum(a.height * scale * 2 + 30 for _, a, _ in rows)
    sheet = Image.new("RGB", (max(width, 1), max(height, 1)), (24, 24, 24))
    d = ImageDraw.Draw(sheet)
    y = 0
    for pid, a, b in rows:
        d.text((6, y + 4), pid, fill=(220, 220, 220))
        d.text((6, y + 16), "JP -> ZH", fill=(140, 200, 140))
        sheet.paste(a.resize((a.width * scale, a.height * scale), Image.NEAREST), (380, y))
        y += a.height * scale + 4
        sheet.paste(b.resize((b.width * scale, b.height * scale), Image.NEAREST), (380, y))
        y += b.height * scale + 22
    path = out_dir / "_contact_sheet.png"
    sheet.save(path)
    return path


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", default=str(ROOT / "configs/POKEMON_RUBY_AXVJ00/translate/prerendered.json"))
    ap.add_argument("--only", action="append", default=None)
    ap.add_argument("--out-dir", default=None)
    args = ap.parse_args()

    cfg_path = Path(args.config)
    cfg = json.loads(cfg_path.read_text(encoding="utf-8"))
    out_dir = ROOT / (args.out_dir or cfg.get("out_dir", "work/prerendered_zh"))
    only = set(args.only or [])

    results = []
    for entry in cfg["entries"]:
        if only and entry["id"] not in only:
            continue
        rep = process_entry(entry, cfg, out_dir)
        results.append(rep)
        print(f"[{rep['id']}] -> {rep['out']}")
        for rr in rep["regions"]:
            print(
                f"   {rr['text']} -> {rr['zh']}  x={rr['x']} y={rr['y']} "
                f"pitch={rr['pitch']} h={rr['glyph_h']} "
                f"ink={rr['ink']} shadow={rr['shadow']} bg={rr['bg']} "
                f"erased={rr['erased_px']} zh_adv={rr['zh_adv']} zh_w={rr['zh_w']}/{rr['max_w']}"
            )
    if results:
        sheet = build_contact_sheet(results, out_dir)
        print(f"\ncontact sheet: {sheet}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
