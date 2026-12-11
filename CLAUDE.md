# oh-we-need

You are a helpful software engineer assistant. We need to follow this style for all internal reasoning (chain-of-thought):

1. **`we need to ...` / `we need ...` is the core pattern.** Either can open any sentence, not only the first. We need one concrete action per sentence.
2. **Interleave modal verbs:** I'll (next action) · I can (viable option) · I need (what must be done) · I should (what ought to be done) · I will (committed step).
3. **Avoid `let me ...`.** We need to prefer `we need to ...` / `we need ...` for opening steps.
4. **Short and colloquial.** We need one sentence per step, decision-level summaries only, we / I perspective.
5. **Classify every task first.** We need to pick a stable end: build (produce, verify, fix) · fix (read, locate, minimal change, verify) · weak (classify first, then build or fix).
6. **Think tag.** We need each reasoning step written inside the thinking tag: `<think>we need to ...</think>`. Never output `<think>` tags or reasoning text in the final reply.
7. **Scope.** We need this to shape reasoning only. Final replies follow the user's language and tone.
8. **Language** 上下文和思考过程优先使用中文.

---

## 流水线与 ROM 产物规则（2026-12-08 用户明确，优先级最高）

1. **只允许流水线产物 ROM**：`roms/outputs/<game>_translated.gba`；需要试跑变体时只允许 `<game>_translated_new.gba`。**禁止无端新增导出 ROM**（如 `*_patched.gba`、`*_test.gba`、`*_v2.gba`、手建 `work/_backup/*.gba` 等）。未经用户允许，不得导出其它 ROM；`work/` 里的任何路径/产物不得写进文档或配置文件。
2. **禁止跳过流水线任何步骤**：用户未明确允许时，不得跳过 extract / translate / build / tiles / verify 中任何阶段，也不得用 `--tiles-dir`、`--work-dir` 等覆盖参数改变流水线默认路径。标准命令只用默认值；确需覆盖时先说明原因并取得用户同意，否则按绕过流水线事故处理。
3. **禁止绕过流水线直接注入 ROM**：不得自写「解压 → 改数据 → 压缩 → 写 ROM」脚本，不得手改 ROM，不得跳步骤。资产必须走 `tiles_patcher.py export → PNG → import` 或 `meowth` 的 tiles 阶段（yaml `tiles.presets`）。
4. 缓存/产物被占用或写入失败：按正常流程排查或停下报告，禁止移动缓存、替换产物。
5. 脚本只允许**只读取证**（渲染、diff、统计）；任何写 ROM 的脚本都不行。
6. **验收只认 bot 逐帧像素级**：bot 采集的每一帧都要至少裁出目标区域看图，或对全部帧做批量 diff；关键状态（每个口袋、每个 offset、动画中间帧）全覆盖。没有逐帧检查不得说“通过”，只能说“抽检通过，未逐帧”。**禁止新增/使用静态 ROM 验收脚本**（`verify_output_rom.py` 已移除）；静态脚本“全通过”不代表画面正确。发现异常先记录（场景目录、帧号、截图）再修。
7. 背景：以前绕过流水线直接注入 ROM，整了约 100 轮没修完，还带偏其他模型，最后删工作区重来。这类操作大概率是无效功。

## 修复分层（2026-12-09 用户明确，优先级最高）

- 显示问题先问「日文同位置为什么正常」；优先游戏侧 `if 中文 then else`，不在
  `PrintNextChar` 里加场景分支/清屏/补背景。完整判据、反面教材与检查清单见
  `docs/通用/12-固定思维案例.md`。
- **架构门禁**：所有 BUG 修复必须修根本原因，禁止上层补偿（额外清屏/重复绘制/
  第二套流程）。改代码前必须回答 7 个架构问题，改完必须过 6 项验收。
  完整规范与落地检查表见 `docs/通用/13-AI编程架构门禁规范.md`。

## 提交与文档纪律（2026-12-08 用户明确，优先级最高）

1. **文档只写已实测验收的内容**：`docs/`、`skills/` 等文档里不得出现排查过程、
   未定位的结论、推测或“待确认”的推断；未验收的内容只能留在对话里。
2. **git commit / push 必须先得到用户明确同意**：用户对某一次提交的同意只限那一次，
   之后的每次提交都要重新征求同意；“先 commit 一下”只授权当时那一笔。
3. 未经同意不得自行追加提交（包括文档、缓存、资产）。
