#!/usr/bin/env python3
"""arch_gate_selftest.py — 架构门禁钩子的自测。

用法（在仓库根目录）：
    python scripts/hooks/arch_gate_selftest.py

用构造的 Edit / Write 请求直接喂给 arch_gate.py，核对放行（0）与拦截（2）。
样例文件写在系统临时目录，不碰仓库里的任何文件。
"""
import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
GATE = os.path.join(HERE, "arch_gate.py")

PAD = ("        tmp[ti++] = 0xF7u;\n"
       "        tmp[ti++] = 0x00u;\n"
       "        tmp[ti++] = 0x01u;\n"
       "        tmp[ti++] = 0xF8u;\n")
ARCH = ("    /* ARCH: 根因=0x080EF614 按字节补位; 为何不在根因处修=测试 */\n")
ERASE = "    Menu_EraseWindowRect(0, 0, 20);\n"


def edit(path, old, new):
    return {"tool_name": "Edit",
            "tool_input": {"file_path": path, "old_string": old, "new_string": new}}


def write(path, content):
    return {"tool_name": "Write", "tool_input": {"file_path": path, "content": content}}


def main():
    tmp = tempfile.mkdtemp()
    scope = os.path.join(tmp, "configs", "X", "hook", "src", "a", "f.c")
    patches = os.path.join(tmp, "configs", "X", "hook", "patches", "p.asm")
    outside = os.path.join(tmp, "scripts", "x.py")
    os.makedirs(os.path.dirname(scope), exist_ok=True)

    def put(text):
        with open(scope, "w", encoding="utf-8") as fh:
            fh.write(text)

    # 按顺序执行：("put", 文本) 先把样例文件写成指定内容，再跑后面的请求。
    cases = [
        ("put", ""),
        ("范围外文件含 memset", write(outside, "memset(a,0,8);\n"), 0),
        ("新增空白字模循环，无说明", edit(scope, "x = 1;", "x = 1;\n" + PAD), 2),
        ("新增空白字模循环，带说明", edit(scope, "x = 1;", "x = 1;\n" + ARCH + PAD), 0),
        ("注释里只出现「补位」二字", edit(scope, "/* 名称 */", "/* 名称不动、字段补位 */"), 0),
        ("命中行原本就在 old_string 里", edit(scope, PAD + "w += 12u;", PAD + "w += 24u;"), 0),
        ("新增清理调用，无说明", edit(scope, "x = 1;", "x = 1;\n" + ERASE), 2),
        ("新增清理调用，带用户已确认",
         edit(scope, "x = 1;", "x = 1;\n    // ARCH: 根因=0x080EB428; 用户已确认=先这样\n" + ERASE), 0),
        ("说明只有根因，缺后半", edit(scope, "x = 1;", "x = 1;\n    // ARCH: 根因=0x080EB428\n" + PAD), 2),
        ("说明后半为空", edit(scope, "x = 1;", "x = 1;\n    // ARCH: 根因=0x080EB428; 已修根因=\n" + PAD), 2),
        ("Write 新文件含 BLANK 宏", write(scope, "#define DETAIL_BLANK_0 0xF7u\n"), 2),
        ("patches 里的 asm 写入空白字模",
         write(patches, ".db 0xF7, 0x00, 0x01, 0xF8\n"), 2),
        ("新增 grid_clear 调用，无说明", edit(scope, "x = 1;", "x = 1;\n    grid_clear_row(3);\n"), 2),
        ("范围外的普通修改", edit(outside, "x = 1;", "x = 1;\n" + PAD), 0),
    ]

    cases += [
        ("put", "int a;\n" + ARCH),
        ("文件已有 ARCH 说明，再新增补位", edit(scope, "int a;", "int a;\n" + PAD), 0),
        ("put", "#define DETAIL_BLANK_0 0xF7u\n#define DETAIL_BLANK_1 0x00u\n"),
        ("Write 覆盖已有文件，信号行未新增",
         write(scope, "#define DETAIL_BLANK_0 0xF7u\n#define DETAIL_BLANK_1 0x00u\nint b;\n"), 0),
    ]

    failed = total = 0
    for case in cases:
        if case[0] == "put":
            put(case[1])
            continue
        name, payload, want = case
        total += 1
        r = subprocess.run([sys.executable, GATE],
                           input=json.dumps(payload).encode("utf-8"),
                           capture_output=True)
        ok = r.returncode == want
        failed += (not ok)
        print(("PASS" if ok else "FAIL"), name, "rc=%d" % r.returncode)
        if r.returncode not in (0, 2):
            print(r.stderr.decode("utf-8", "replace"))
    print("通过 %d / %d" % (total - failed, total))
    return 1 if failed else 0


if __name__ == "__main__":
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass
    sys.exit(main())
