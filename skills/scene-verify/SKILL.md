---
name: scene-verify
description: 用原版 + 日版汉化 + 美版汉化参考三 ROM 对同一场景逐帧验收（必须逐帧，不得抽帧）
---

# 场景汉化验收（三 ROM、逐帧）

## 输入

- 场景名（`bot-scene-builder` 产出，已登记存档）；
- 三 ROM：
  - 原版：`roms/origin/POKEMON_RUBY_AXVJ00.gba`
  - 日版汉化：`roms/outputs/POKEMON_RUBY_AXVJ00_translated.gba`（流水线产物，SHA 记入报告）
  - 参考：`roms/translated/宝可梦红宝石美版汉化.gba`
- 存档：原版/日版汉化共用同一份；CN 参考用 CN 可读 sav，或 `--no-prove`。

## 步骤

### 1. 跑三次采集

```bash
# 原版 vs 日版汉化（默认两侧）
python bot/run.py <gameId> <scene>

# CN 参考（两侧都指 CN ROM；日版 sav 读不了时加 --no-prove）
python bot/run.py <gameId> <scene> \
  --origin "roms/translated/宝可梦红宝石美版汉化.gba" \
  --translated "roms/translated/宝可梦红宝石美版汉化.gba" --no-prove
```

### 2. 逐帧读取（硬要求）

- **每一帧**都要裁目标区域放大 4–8x 或直接看整帧；
- 关键状态（每个口袋/每一项/每个 offset/动画中间帧）必须全覆盖；
- 建议按 manifest 的 `scene_step` 列出帧表，逐帧打勾。

### 3. 对照

- 与 CN 参考同位帧对比（文字、颜色、位置、裁切、残字）；
- 与日版原版对比（是否引入了不该动的地方）；
- 差异记录：场景目录 + 帧号 + 截图路径，先记录后修。

### 4. 通过标准

- 文字完整、无残字、无裁切、颜色正确、位置与 CN 参考一致
  （或差异有明确、已记录的理由）；
- 未逐帧检查只能写“抽检通过，未逐帧”，**禁止写“通过”**。

## 输出

- 帧表（帧号 / 状态 / 结论）；
- 关键截图路径（必要时裁剪放大图）；
- 遗留问题清单；
- 三 ROM 的 SHA256。

## 禁止

- 抽帧验收、未逐帧报通过；
- 跳过 CN 参考对照；
- 发现异常后不记录就继续下一项。
