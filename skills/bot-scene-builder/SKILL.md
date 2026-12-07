---
name: bot-scene-builder
description: 用指定存档 + 行为清单生成 bot 采集场景，并做队长模型层面的初步验收（存档登记、读档证明、帧对齐、状态覆盖）
---

# bot 场景生成（存档 + 行为 → 场景）

## 何时用

用户给出「某个存档 + 某个界面的全部操作」，需要 bot 采集帧供汉化或验收。

## 固定步骤

### 1. 存档入库

- 复制到 `bot/scenes/<gameId>/saves/<scene>.sav`，**禁止放 `work/`**；
- 在 `bot/scenes/<gameId>/saves/scene_saves.json` 的 `scenes` 加
  `"<scene>": "<file>.sav"`，`substitute_notes` 写来源与日期（有 SHA 就写）；
- 一份存档可被多个场景复用（如 `Route118_68-7.sav`）。

### 2. 场景脚本

- 放 `bot/scenes/<gameId>/<scene>.lua`，照抄 `_lib.lua` 模式：
  `L.preamble(api)` → `L.open_menu_at(api, L.MENU.XXX)` →
  `api.tap(key, 帧数, wait)` / `api.burst(name, n, step)` / `api.shot(name)`；
- 每个状态至少 1 帧 + 连帧 `burst`；每个子界面都进入一次；
- 退出路径（B/关闭）也要拍，回归用。

### 3. 运行

```bash
python bot/run.py <gameId> <scene>
```

- 必须看到两侧 `[PROVE] OK`（读档证明）；不 OK 就换存档或修场景，不能跳过；
- 产物在 `work/<gameId>/bot/<scene>/<时间戳>/`，含 `origin/`、`translated/`、
  `manifest.json`（pairs 逐帧对齐）。

### 4. 队长模型初步验收（硬门槛）

- manifest 的 pairs 全部对齐；
- 帧覆盖行为清单：每一步至少 1 帧，每个子界面至少 1 帧；
- 逐帧抽查不低于 30%，**关键状态（每个口袋/每一项/每个 offset/动画中间）
  必须全部看过**；
- 输出：场景目录、帧号表、异常截图。完整逐帧验收交 `scene-verify`。

## 已知坑

- CN 参考版 ROM 不能直接读日版 sav：用 `--no-prove`，或换 CN 可读的 sav；
- 室内场景用室内存档（野外按 A 会触发遇敌，RNG 让两侧分叉）；
- `tap` 的 wait 不足会截到动画中间，先用连帧/settle 确认再定 wait；
- 场景帧数多时，先看 manifest 的 scene_step 列表再裁图。

## 验收清单

- [ ] 存档在 `bot/scenes/<gameId>/saves/` 且已登记
- [ ] `scene.lua` 在 `bot/scenes/<gameId>/`
- [ ] 两侧 `[PROVE] OK`
- [ ] manifest 帧对齐
- [ ] 关键状态逐帧看过（截图留档）
