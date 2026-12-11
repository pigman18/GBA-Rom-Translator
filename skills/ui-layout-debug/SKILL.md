---
name: ui-layout-debug
description: GBA 汉化 UI 文字/布局问题定位与修复工作流（判层→文档/静态/GDB 取证→界面层修复→逐帧验收）。遇到「某界面文字错位/叠字/残留/被裁/固定字段冲突」时先加载。
whenToUse: 任何界面显示问题——列表/菜单/摘要里的中文名、性别/Lv、图标、固定列错位、叠字、残留旧字、字模覆盖；尤其当改完仍反复出现、或怀疑是共享渲染器 vs 游戏侧几何问题时。不用于纯翻译/数据问题。
---

# UI 文字/布局问题工作流

来源：BUG-49（查找列表滚动乱码）、BUG-50（五字名挤出固定列）的完整过程。
每一步都必须有实测证据；禁止凭记忆或摘要直接改代码。

## 0. 判层（先回答，再动手）

按 `docs/通用/12-固定思维案例.md`：

1. origin 同位置正常吗？
2. 错的是字模内容，还是列/行几何/字段宽度？
3. 产生这份数据的游戏函数是谁（长度/复制/清屏/表项/绘制参数）？
4. 游戏自己有没有现成的清理/绘制/长度函数？能不能改它的参数？

按 `docs/通用/13-AI编程架构门禁规范.md` 回答 7 问，并明确：
**共享渲染器（PrintNextChar/text_draw/text_tile）只在「所有场景都错」时才动；单窗口问题走游戏侧 hook / patches。**

补位不禁止，但只用于字段宽度对齐（`12` 文档 §4.1）。新增补位/清理动作前，先回答
「产生这个问题的游戏函数是谁、为什么不改它」，并写进改动处的 `ARCH:` 说明行；
编辑门禁 `scripts/hooks/arch_gate.py` 会拒绝没有说明的改动。

## 1. 文档与历史证据

- 读 `docs/START_HERE.md`、`通用/10/11/12/13`、对应游戏的 `20/30/40/70`。
- 搜相关地址/常量/旧 BUG：
  ```bash
  grep -rn "0x080EBC\|关键词\|BUG-xx" docs/
  ```
- 列出「已证实 / 已证伪 / 待验证」，不要重复旧失败路线。

## 2. BG 分层与列定位（只读取证）

- 采集带 `vram.bin/pal.bin/io.bin` 的帧（`api.shot`，不要 burst）。
- 分离目标层并核对寄存器：
  ```bash
  python scripts/tilemap/render_bg_layer.py <run> --frame <NNN> --layer bg3 --scale 4 --out out.png
  ```
- 解析 map：`addr = map_base + row*64 + col*2`；12px 字要看 ty 与 ty+1。
- 用只读脚本做批量判据（示例：查找列表）：
  ```bash
  python scripts/tilemap/scan_search_rows.py <run_dir>
  ```

## 3. 静态反汇编（找固定列/常量）

```bash
export PATH="/c/Program Files (x86)/Arm GNU Toolchain arm-none-eabi/14.2 rel1/bin:$PATH"
arm-none-eabi-objdump -D -b binary -m armv4t -M force-thumb \
  --adjust-vma=0x08000000 --start-address=0x080EBCB4 --stop-address=0x080EBD40 \
  roms/origin/POKEMON_RUBY_AXVJ00.gba
```

- 对照 `tools/pokeruby/src/`（先查本地源码，不要下载）。
- 区分：**文本流推进**（字节/像素决定列）vs **固定列绘制**（movs rX,#col 的 map 块拷贝）。
- 对固定列，列出它覆盖哪些列、在文字前还是文字后绘制。

## 4. GDB 动态取证（确认真实调用与列）

- `MenuPrint` 探针（0x0806F16C）看 `r0=buf r1=left r2=top LR`。
- 行桩/注入结构在 EWRAM（如 `0x0203FD04`）可直接从该帧 `ram.bin` 读参数。
- 需要写入者时用 watchpoint 盯 map 格（如 `0x0600F4AC`），记录「谁写的、值、PC/LR」。
- 结论必须落到：这一格由哪段代码、在什么时机、用什么列号写入。

## 5. 修复（界面层优先）

- 名字/字段宽度问题：在**该界面的行 hook** 里按 `GetStringWidth` 重建缓冲，不碰 `PrintNextChar`。
  补位只用于把字段对齐到固定宽度；加空白字模的理由若是「擦掉残留」而不是对齐字段，
  先按 `13` 文档 §3 查游戏的清理范围，边界见 `12` 文档 §4.1。
- 固定列/图标：在 `patches/*.asm` 改**单点常量**（`movs rX,#col`），并确认只影响该行函数、不影响相邻列表。
- 若该绘制函数被多个界面共用（GDB `MenuPrint` 的 LR 命中我方 hook 可确认），
  且字段宽度随条目变化（中文 12px/字、英文 8px/字节）：不要在静态常量上二选一，
  由打印 hook 算本行图标列 → 写 EWRAM 恒零邮箱 → 小桩读邮箱替换 `movs rX,#col`
  （`bx lr` 回原指令）。小桩不碰栈、不改 r0/r3，否则会破坏被调函数的栈参数。
- 注入式 tile 池：由界面 hook 指定 col0/列掩码/行 base/共用列；引擎不认识窗口。
- **陷阱：`hook/link/game.ld` 只有 ROM 段**。`game.bin` 里的 C 全局/静态变量写入无效，
  跨 C/.s 的运行时参数必须放实测空闲的 EWRAM，并在 800+ 份 origin ram.bin 中验证该区恒零。
- 补位只用于字段宽度对齐，边界见 `docs/通用/12-固定思维案例.md` §4.1。新增补位
  （空白字模、`BLANK`/`PAD` 宏）或清理调用时，必须在改动处写
  `ARCH: 根因=<地址>; 为何不在根因处修=<具体障碍>`（另两种写法见 12 文档 §4.1），
  否则编辑门禁 `scripts/hooks/arch_gate.py` 会拒绝修改。
- 空白字模：`F7 00 01 F8`（gidx 248，字库全 0 槽）会真实绘制；`F7 00 00 F8` 越界只推进。
- 改完先手动跑一次 `patchs` 对应的 armips/构建，反汇编确认字节。

## 6. 验收（缺一不可）

- 目标场景逐帧：滚动每一步、burst 每帧、进出动画；不能只看 settle。
- 证据双轨：tilemap 列校验（脚本）+ 逐帧读图（含 BG3 层单独渲染）。
- 内容校验：固定列字模与 origin 同内容逐字节比对（数字/符号）。
- 回归矩阵：`nav_full / pokemon_menu / start_menu / save / bag / dex / options`，
  采集 exit 0 + 联系表逐帧查看。
- 静态验收 `scripts/verify/verify_output_rom.py`；产物流水线只允许标准 `_translated.gba`。
- 文档只写「已实测并验收」的机制/修法；未验证的留在对话。

## 7. 可复用资产

- 最小复现场景：`bot/scenes/POKEMON_RUBY_AXVJ00/_probe_nav_search_5char.lua`（滚动步数用 `BOT_5CHAR_DOWN` 控制）。
- 只读扫描：`scripts/tilemap/scan_search_rows.py`（共用 tile 覆盖/固定列偏移）。
- 每次新界面：复制场景，按本流程先取证再改。
