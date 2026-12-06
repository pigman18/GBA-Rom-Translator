#!/usr/bin/env python3
"""scripts/tilemap/render_bg_layer.py — 把一帧的指定 BG 层单独渲染成 PNG

## 要回答的问题

bot 的合成截图会把 BG0 文字、BG1/BG2 框、BG3 卡片叠在一起；
诊断「字缺笔 / 框残影 / 标签被盖」时，必须先知道异常属于哪一层、
在 tilemap 的哪一格。本脚本只读该帧的 vram/pal/io 三件套，
按 BGxCNT 的 char/map base、size、4/8bpp、翻转、调色板，
把指定层原样渲染出来（透明像素填黑底），用于逐像素/tilemap 级取证。

## 用法

    # 渲染 translated 侧第 197 帧的 BG0（文字层）
    python scripts/tilemap/render_bg_layer.py \
        work/POKEMON_RUBY_AXVJ00/bot/bug42_summary_move_detail/20261206T220941_051629 \
        --frame 197 --layer bg0

    # 指定 origin 侧、4 倍放大、输出路径
    python scripts/tilemap/render_bg_layer.py <run_dir> --frame 197 --layer bg1 \
        --side origin --scale 4 --out work/_bug43_pixel/bg1_197.png

    # run_dir 也可以直接是 side 目录（里面就是 197.vram.bin 等）
    python scripts/tilemap/render_bg_layer.py <run>/translated --frame 197 --layer bg0

## 约定 / 注意

- 必须是有五件套 dump 的帧（`api.shot` 帧）；`burst` 只有 PNG，没有 vram.bin。
- 默认滚动按 0 处理（菜单/摘要通常为 0）；`--scroll io` 读 BGxHOFS/VOFS。
  某些 bot io dump 的滚动寄存器是模拟器回读值，未必可信，异常时先用默认 0。
- 透明像素（调色板 index 0）填 `--bg`（默认黑）。
- 只画 BG 层，不画 OAM/BG 优先级；这是有意的：用来单独看字模/tilemap。
"""
from __future__ import annotations

import argparse
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src"))

import numpy as np                                    # noqa: E402
from PIL import Image                                 # noqa: E402

LAYERS = {"bg0": 0, "bg1": 1, "bg2": 2, "bg3": 3}
SCREEN_W, SCREEN_H = 240, 160
VRAM_SIZE = 0x18000
PAL_BG_SIZE = 512       # 16 banks × 16 colors × 2B（8bpp 只用前 256 色）


def u16(buf: bytes, off: int) -> int:
    return struct.unpack_from("<H", buf, off)[0]


def bgr555_to_rgb(c: int) -> tuple[int, int, int]:
    return ((c & 0x1F) * 255 // 31,
            ((c >> 5) & 0x1F) * 255 // 31,
            ((c >> 10) & 0x1F) * 255 // 31)


def find_frame_dir(run: Path, side: str) -> Path:
    """run 可以是「含 origin/translated 的 run 目录」，也可以直接是 side 目录。"""
    side_dir = run / side
    if side_dir.is_dir():
        return side_dir
    if (run / "vram.bin").is_file() or any(run.glob("*.vram.bin")):
        return run
    raise SystemExit(f"找不到 {run}/{side} 或 side 目录")


def load_dumps(side_dir: Path, frame: str):
    frame = frame.replace(".png", "").replace(".vram.bin", "")
    paths = {
        "vram": side_dir / f"{frame}.vram.bin",
        "pal": side_dir / f"{frame}.pal.bin",
        "io": side_dir / f"{frame}.io.bin",
    }
    missing = [str(p) for p in paths.values() if not p.is_file()]
    if missing:
        raise SystemExit(
            "缺 dump 文件（该帧必须有 shot 五件套，burst 没有）：\n  "
            + "\n  ".join(missing)
        )
    vram = paths["vram"].read_bytes()
    pal = paths["pal"].read_bytes()
    io = paths["io"].read_bytes()
    if len(vram) < VRAM_SIZE:
        raise SystemExit(f"vram.bin 长度 {len(vram)} < 0x{VRAM_SIZE:X}")
    if len(pal) < PAL_BG_SIZE:
        raise SystemExit(f"pal.bin 长度 {len(pal)} < {PAL_BG_SIZE}")
    if len(io) < 0x10:
        raise SystemExit(f"io.bin 长度 {len(io)}，读不到 BGxCNT")
    return paths, vram, pal, io, frame


def render_layer(vram: bytes, pal: bytes, io: bytes, layer: int,
                 use_io_scroll: bool, bg_rgb: tuple[int, int, int],
                 alpha: bool, scroll_x: int | None = None,
                 scroll_y: int | None = None) -> np.ndarray:
    dispcnt = u16(io, 0x00)
    cnt = u16(io, 0x08 + 2 * layer)
    if not (dispcnt & (1 << (8 + layer))):
        print(f"[warn] DISPCNT=0x{dispcnt:04X} 没开 BG{layer}，仍按 CNT 渲染")

    char_base = ((cnt >> 2) & 3) * 0x4000
    color8 = bool((cnt >> 7) & 1)
    map_base = ((cnt >> 8) & 0x1F) * 0x800
    size = (cnt >> 14) & 3
    map_w = 64 if size in (1, 3) else 32
    map_h = 64 if size in (2, 3) else 32
    blocks_x = map_w // 32

    if scroll_x is not None or scroll_y is not None:
        hofs = (scroll_x or 0) & 0x1FF
        vofs = (scroll_y or 0) & 0x1FF
    elif use_io_scroll:
        hofs = u16(io, 0x10 + 4 * layer) & 0x1FF
        vofs = u16(io, 0x12 + 4 * layer) & 0x1FF
    else:
        hofs = vofs = 0

    out = np.zeros((SCREEN_H, SCREEN_W, 4), dtype=np.uint8)
    out[..., 0:3] = bg_rgb
    out[..., 3] = 0 if alpha else 255

    for y in range(SCREEN_H):
        my_abs = (y + vofs) & (map_h * 8 - 1)
        my, py = my_abs // 8, my_abs & 7
        for x in range(SCREEN_W):
            mx_abs = (x + hofs) & (map_w * 8 - 1)
            mx, px = mx_abs // 8, mx_abs & 7
            block = (my // 32) * blocks_x + (mx // 32)
            entry_off = map_base + block * 0x800 + (my & 31) * 64 + (mx & 31) * 2
            entry = u16(vram, entry_off)
            tile = entry & 0x3FF
            row = 7 - py if entry & 0x800 else py
            col = 7 - px if entry & 0x400 else px

            if color8:
                off = char_base + tile * 64 + row * 8 + col
                if off >= len(vram):
                    continue
                idx = vram[off]
                if idx == 0:
                    continue
                c = u16(pal, idx * 2)
            else:
                off = char_base + tile * 32 + row * 4 + (col >> 1)
                if off >= len(vram):
                    continue
                b = vram[off]
                idx = (b >> 4) if (col & 1) else (b & 0x0F)
                if idx == 0:
                    continue
                palbank = (entry >> 12) & 0x0F
                c = u16(pal, (palbank * 16 + idx) * 2)

            out[y, x, 0:3] = bgr555_to_rgb(c)

    print(
        f"[bg{layer}] DISPCNT=0x{dispcnt:04X} BG{layer}CNT=0x{cnt:04X} "
        f"char=0x{char_base:05X} map=0x{map_base:05X} "
        f"size={map_w}x{map_h} {'8bpp' if color8 else '4bpp'} "
        f"prio={cnt & 3} scroll=({hofs},{vofs})"
    )
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description="单独渲染 bot 截帧的某个 BG 层")
    ap.add_argument("run", type=Path, help="bot run 目录，或直接的 side 目录")
    ap.add_argument("--frame", required=True, help="帧号，如 197（不要 .png）")
    ap.add_argument("--layer", choices=sorted(LAYERS), default="bg0")
    ap.add_argument("--side", choices=("translated", "origin"), default="translated")
    ap.add_argument("--scale", type=int, default=4, help="最近邻放大倍数（默认 4）")
    ap.add_argument("--out", type=Path, default=None)
    ap.add_argument("--bg", default="000000", help="透明像素的底色 RRGGBB")
    ap.add_argument("--alpha", action="store_true", help="输出透明背景（RGBA）")
    ap.add_argument("--scroll", choices=("zero", "io"), default="zero",
                    help="滚动来源：zero=0（默认），io=读 BGxHOFS/VOFS")
    ap.add_argument("--scroll-x", type=int, default=None,
                    help="手动指定 BGxHOFS（优先于 --scroll）")
    ap.add_argument("--scroll-y", type=int, default=None,
                    help="手动指定 BGxVOFS（优先于 --scroll）")
    args = ap.parse_args()

    side_dir = find_frame_dir(args.run, args.side)
    paths, vram, pal, io, frame = load_dumps(side_dir, args.frame)
    bg = tuple(int(args.bg[i:i + 2], 16) for i in (0, 2, 4))

    arr = render_layer(vram, pal, io, LAYERS[args.layer],
                       args.scroll == "io", bg, args.alpha,
                       args.scroll_x, args.scroll_y)
    if args.alpha:
        img = Image.fromarray(arr, "RGBA")
    else:
        img = Image.fromarray(arr[..., :3], "RGB")
    if args.scale != 1:
        img = img.resize((SCREEN_W * args.scale, SCREEN_H * args.scale),
                         Image.NEAREST)

    if args.out is None:
        out_dir = ROOT / "work" / "_bg_render"
        out_dir.mkdir(parents=True, exist_ok=True)
        run_name = args.run.resolve().name
        out = out_dir / f"{run_name}_{args.side}_{frame}_{args.layer}.png"
    else:
        out = args.out
        out.parent.mkdir(parents=True, exist_ok=True)
    img.save(out)
    print(f"[out] {out}  ({img.width}x{img.height})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
