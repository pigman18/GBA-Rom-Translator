#!/usr/bin/env python3
"""arch_gate.py — 显示/文本类改动的架构门禁（Claude Code PreToolUse 钩子）。

目的（用户 2026-12-11）：
    补位本身不是错误；错误是不管什么问题都拿补位去做，顾头不顾腚，
    导致反复返工。本门禁不判断改法对错，只做一件事：
    每次新增「补位/清理」类动作时，强制在改动处写明
    「根因在哪」「为什么不修根因」。写不出来就先去查。

拦截范围：
    configs/<game>/hook/src/**、configs/<game>/hook/patches/**
    的 Edit / Write / MultiEdit，且只看**新增的行**（改之前就有的行不算）。

放行条件（满足任一）：
    - 新增行里没有补位/清理信号；
    - 目标文件里已有 ARCH 说明行（三个等号后都要有内容）：
        ARCH: 根因=<出问题的游戏函数/地址>; 为何不在根因处修=<具体障碍>
        ARCH: 根因=<地址>; 已修根因=<本改动如何修的>
        ARCH: 根因=<地址>; 用户已确认=<用户同意的要点>

自测：
    python scripts/hooks/arch_gate_selftest.py
退出码：0 放行，2 拦截。
"""
import json
import re
import sys

SCOPE_RE = re.compile(
    r"[\\/]configs[\\/][^\\/]+[\\/]hook[\\/](?:src|patches)[\\/]", re.I)
# 说明必须写在同一行：空白只认空格/制表符，后半段至少一个非空白字符，
# 否则下一行代码会被当成本段内容。
ARCH_RE = re.compile(
    r"ARCH[ \t]*:[ \t]*根因[ \t]*=[ \t]*(\S[^\n;]*?);[ \t]*"
    r"(?:为何不在根因处修|已修根因|用户已确认)[ \t]*=[ \t]*(\S[^\n]*)")

# 两个字节之间允许隔一条赋值前缀（C 里四个字节常分四条语句写）。
_SEP = r"\s*[;,]\s*[\w\[\]\+\.\-\s=]{0,32}"

# (名称, 正则)。只认「动作」，不认「补」字：注释里的「补丁/补位」不算。
SIGNALS = (
    ("写入 12px 空白字模 F7 00 01 F8",
     re.compile(r"0xF7[uUlL]*" + _SEP + r"0x(?:00|0)[uUlL]*"
                + _SEP + r"0x01[uUlL]*" + _SEP + r"0xF8[uUlL]*"
                r"|F7\s+00\s+01\s+F8", re.I)),
    ("补位/空白标识符（BLANK / PAD）",
     re.compile(r"\b\w*(?:BLANK|PAD_|_PAD\b|PadTo|pad_to)\w*\b")),
    ("清理/擦除/填充调用",
     re.compile(r"\b\w*(?:Erase|ClearWindow|FillWindow|clear_|_clear|"
                r"fill_|_fill|memset)\w*\s*\(", re.I)),
)


def _lines(text):
    return [ln for ln in text.splitlines() if ln.strip()]


def added_lines(old_text, new_text):
    """new_text 里不在 old_text 中出现的行（按整行比较，忽略空行）。"""
    old = set(_lines(old_text))
    return [ln for ln in _lines(new_text) if ln not in old]


def read_old_content(path):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            return fh.read()
    except OSError:
        return ""


def main():
    try:
        data = json.loads(sys.stdin.buffer.read().decode("utf-8", "replace"))
    except ValueError:
        return 0
    tool = data.get("tool_name", "")
    ti = data.get("tool_input") or {}
    path = str(ti.get("file_path", ""))
    if tool not in ("Edit", "Write", "MultiEdit") or not SCOPE_RE.search(path):
        return 0

    old_content = read_old_content(path)
    if tool == "Write":
        new_text, old_text = str(ti.get("content", "")), old_content
    else:
        edits = ti.get("edits") or []
        if not edits and "new_string" in ti:
            edits = [ti]
        pairs = [(str(e.get("old_string", "")), str(e.get("new_string", "")))
                 for e in edits]
        new_text = "\n".join(n for _, n in pairs)
        old_text = "\n".join(o for o, _ in pairs)

    # 空白字模的四个字节常分四行写，所以信号在整个新增文本上匹配。
    added = "\n".join(added_lines(old_text, new_text))
    hits = []
    for name, rx in SIGNALS:
        m = rx.search(added)
        if m:
            where = added[:m.start()].count("\n") + 1
            hits.append("{}（新增文本第 {} 行）：{}".format(
                name, where, m.group(0).replace("\n", " ")[:80]))
    if not hits:
        return 0

    if ARCH_RE.search(new_text) or ARCH_RE.search(old_content):
        return 0

    out = sys.stderr.buffer
    out.write(("架构门禁：本次改动新增了「补位/清理」类动作，但没有写架构说明。\n"
               "文件：{p}\n"
               "命中：\n{h}"
               "补位本身不禁止；禁止的是不问根因、什么都拿补位去做。\n"
               "先回答：产生这个问题的游戏函数是谁？为什么不改它？\n"
               "然后在本次改动里加一行注释（三选一，每个等号后都要有内容）：\n"
               "  ARCH: 根因=<出问题的游戏函数/地址>; 为何不在根因处修=<具体障碍>\n"
               "  ARCH: 根因=<地址>; 已修根因=<本改动如何修的>\n"
               "  ARCH: 根因=<地址>; 用户已确认=<用户同意的要点>\n"
               "答不出「为何不在根因处修」：先按 docs/通用/13-AI编程架构门禁规范.md"
               " §4 回答 7 问，再改。\n").format(
                   p=path,
                   h="".join("  - {}\n".format(h) for h in hits)).encode("utf-8"))
    out.flush()
    return 2


if __name__ == "__main__":
    sys.exit(main())
