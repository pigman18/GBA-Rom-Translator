"""修复译文开头的 \\0X 参数丢失（2026-11-27，战斗信息修复批次）。

## 数据层实测（14638 条全量核对，非推演）

把原文开头的 `\\0X` 参数与译文逐条比对，三类互不重叠：

| 组 | 特征 | 条数 | 处理 |
|---|---|---|---|
| A | 译文**开头**是 `\\CCxx`（参数被误转成控制码） | 15 | 句首 `\\CC` 换回参数，句尾保留 |
| B | 译文**完全不含** `\\CC` | 49 | 参数直接补回开头 |
| C | `\\CC` 出现在**句中** | 4 | 不自动改，列清单人工处理 |

另有 69 条：参数已在句中（译者有意前移），**一字节不动**。

## 为什么 A 组这样改是对的

```
JP: \\02の / こんらんが とけた\\CC09
CN: \\CC09的混乱状态解除\\n了!\\CC09
     ↑ 句首这个本该是 \\02（宝可梦名参数）
```
句尾的 `\\CC09` 是原文本来就有的，只有句首那个被误转，所以只换第一个。

## 用法

    python scripts/verify/fix_param_loss.py --dry-run
    python scripts/verify/fix_param_loss.py --apply
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import sys
from pathlib import Path

P = (
    Path(__file__).resolve().parents[2]
    / "configs"
    / "POKEMON_RUBY_AXVJ00"
    / "translate"
    / "texts_translated.json"
)

BS = chr(92)
CC_RE = re.compile(re.escape(BS) + r"CC[0-9A-Fa-f]{2}")


def lead_params(s: str) -> str:
    i = 0
    while i + 2 < len(s) and s[i] == BS and s[i + 1] == "0":
        i += 3
    return s[:i]


def split_params(lp: str) -> list[str]:
    return [lp[i:i + 3] for i in range(0, len(lp), 3)]


def classify(o: str, t: str) -> tuple[str, str] | None:
    """返回 (组别, 说明)；不属任何组返回 None。"""
    lp = lead_params(o)
    if not lp or lead_params(t):
        return None
    paras = split_params(lp)
    if any(p in t for p in paras):
        return None  # 参数已在句中
    m = CC_RE.match(t)
    if m:
        # 句首就是 \\CC：只有参数恰好 1 个时能机械换回，否则交人工
        if len(paras) == 1:
            return "A", paras[0]
        return "C", paras[0]
    if CC_RE.search(t):
        return "C", paras[0]
    return "B", lp


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--only", choices=["A", "B", "C"], default="A",
                    help="只修某一组。默认只修 A（句首 \\CC 换回参数，无翻译歧义）；"
                         "B 组需要定参数插入位置、C 组在句中，都需人工定，不自动改")
    a = ap.parse_args()

    d = json.loads(P.read_text("utf-8"))
    groups: dict[str, list] = {"A": [], "B": [], "C": []}

    for i, e in enumerate(d):
        o = e.get("original") or ""
        t = e.get("translated") or ""
        if not t:
            continue
        r = classify(o, t)
        if r:
            groups[r[0]].append((i, r[1], o, t))

    print("A 句首是 \\CC : %d 条" % len(groups["A"]))
    print("B 完全无 \\CC : %d 条" % len(groups["B"]))
    print("C \\CC 在句中 : %d 条（不自动修）" % len(groups["C"]))
    print()

    todo = []
    if "A" in a.only:
        for i, para, _o, t in groups["A"]:
            m = CC_RE.match(t)
            new = para + t[m.end():]
            todo.append((i, t, new, "A"))
    if "B" in a.only:
        todo += [(i, t, lp + t, "B") for i, lp, _o, t in groups["B"]]

    print("将修 %d 条：" % len(todo))
    for i, old, new, g in todo:
        print("[%s][%d]" % (g, i))
        print("   旧:", repr(old[:64]))
        print("   新:", repr(new[:64]))
    print()
    if groups["C"]:
        print("=== C 组（人工处理清单）===")
        for i, para, o, t in groups["C"]:
            print("[%d] 应补参数 %r" % (i, para))
            print("   JP:", o[:56].replace(chr(10), " / "))
            print("   CN:", t[:56])

    if a.apply and todo:
        shutil.copy2(P, P.with_suffix(".json.bak_param"))
        for i, _o, new, _g in todo:
            d[i]["translated"] = new
        P.write_text(json.dumps(d, ensure_ascii=False, indent=1), "utf-8")
        print("\n[OK] 已写入 %d 条，备份 %s.bak_param" % (len(todo), P.name))
    else:
        print("\n[dry-run] 未写入。加 --apply 执行。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
