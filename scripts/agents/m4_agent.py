#!/usr/bin/env python3
"""MiniMax M4 外部子代理调用器（走本地 Anthropic 兼容代理）。

用途：当 Claude Code 的 Agent 工具不能指定第三方模型时，用本脚本把
一个自包含子任务交给 MiniMax M4，读取其纯文本输出（例如 SVG / PIL 绘制脚本 /
生图提示词）。不修改仓库，不调用工具，只做一次文本补全。

用法：
  python scripts/agents/m4_agent.py --prompt-file work/prompt.md --out work/m4_out.md
  python scripts/agents/m4_agent.py --prompt "..." --out work/m4_out.md --max-tokens 8192

环境变量（均可选）：
  M4_AGENT_BASE_URL   默认 http://127.0.0.1:3425
  M4_AGENT_MODEL      默认 auto/minimax-m4
  ANTHROPIC_AUTH_TOKEN 若设置则作为 Authorization: Bearer 发送
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import urllib.error
import urllib.request

DEFAULT_BASE = os.environ.get("M4_AGENT_BASE_URL", "http://127.0.0.1:3425")
DEFAULT_MODEL = os.environ.get("M4_AGENT_MODEL", "auto/minimax-m4")


def image_block(path: str) -> dict:
    import base64
    import mimetypes

    media_type = mimetypes.guess_type(path)[0] or "image/png"
    with open(path, "rb") as f:
        data = base64.b64encode(f.read()).decode("ascii")
    return {
        "type": "image",
        "source": {"type": "base64", "media_type": media_type, "data": data},
    }


def call_m4(base: str, model: str, system: str | None, prompt: str,
            max_tokens: int, timeout: int, images: list[str] | None = None) -> dict:
    content: list[dict] = []
    for path in images or []:
        content.append(image_block(path))
    content.append({"type": "text", "text": prompt})
    payload = {
        "model": model,
        "max_tokens": max_tokens,
        "messages": [{"role": "user", "content": content}],
    }
    if system:
        payload["system"] = system
    data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    headers = {
        "content-type": "application/json",
        "anthropic-version": "2023-06-01",
    }
    token = os.environ.get("ANTHROPIC_AUTH_TOKEN")
    if token:
        headers["authorization"] = f"Bearer {token}"
    req = urllib.request.Request(
        base.rstrip("/") + "/v1/messages", data=data, headers=headers, method="POST")
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def extract_text(body: dict) -> str:
    parts = []
    for block in body.get("content", []):
        if block.get("type") == "text":
            parts.append(block.get("text", ""))
    return "".join(parts)


def main() -> int:
    ap = argparse.ArgumentParser(description="调用 MiniMax M4 执行一次性文本子任务")
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--prompt", help="任务提示词")
    g.add_argument("--prompt-file", help="任务提示词文件（UTF-8）")
    ap.add_argument("--system", help="system 提示词")
    ap.add_argument("--image", action="append", default=None,
                    help="附带图像（可重复）；作为 image content block 发给多模态模型")
    ap.add_argument("--out", help="输出文本文件（UTF-8）；省略则打印到 stdout")
    ap.add_argument("--raw-out", help="把完整 JSON 响应写到该文件")
    ap.add_argument("--model", default=DEFAULT_MODEL)
    ap.add_argument("--base-url", default=DEFAULT_BASE)
    ap.add_argument("--max-tokens", type=int, default=8192)
    ap.add_argument("--timeout", type=int, default=300)
    args = ap.parse_args()

    if args.prompt_file:
        prompt = open(args.prompt_file, encoding="utf-8").read()
    else:
        prompt = args.prompt

    try:
        body = call_m4(args.base_url, args.model, args.system, prompt,
                       args.max_tokens, args.timeout, args.image)
    except urllib.error.HTTPError as e:
        sys.stderr.write(f"HTTP {e.code}: {e.read().decode('utf-8', 'replace')}\n")
        return 1
    except Exception as e:  # noqa: BLE001 - CLI 需要把网络错误完整报出
        sys.stderr.write(f"调用失败: {e}\n")
        return 2

    if args.raw_out:
        with open(args.raw_out, "w", encoding="utf-8") as f:
            json.dump(body, f, ensure_ascii=False, indent=2)

    text = extract_text(body)
    if not text:
        sys.stderr.write("响应里没有 text 块；完整响应已写入 --raw-out（若指定）\n")
        sys.stderr.write(json.dumps(body, ensure_ascii=False)[:2000] + "\n")
        return 3

    if args.out:
        with open(args.out, "w", encoding="utf-8") as f:
            f.write(text)
        usage = body.get("usage", {})
        sys.stderr.write(
            f"模型 {body.get('model', args.model)} 输出 {len(text)} 字符，"
            f"usage={usage}\n")
    else:
        sys.stdout.write(text)
        if not text.endswith("\n"):
            sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
