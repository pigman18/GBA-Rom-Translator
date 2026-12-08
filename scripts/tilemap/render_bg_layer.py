#!/usr/bin/env python3
"""兼容入口：本脚本已升级并重命名为 render_layers.py。

旧命令（本文件）仍可用，参数完全一致；新代码请直接调用：

    python scripts/tilemap/render_layers.py <run> --frame 197 --layer all
    python scripts/tilemap/render_layers.py <run> --frame 197 --export-all work/_layers
"""
from pathlib import Path
import runpy

runpy.run_path(str(Path(__file__).with_name("render_layers.py")),
               run_name="__main__")
