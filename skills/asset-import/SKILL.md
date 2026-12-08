---
name: asset-import
description: 同场景找美/日版同位图，区分 sprite 与 BG tile，按尺寸与结构选路线导入，并输出地址清单做逐项覆盖检查
---

# 非文本资产汉化导入

## 0. 三 ROM

| 角色 | 路径 |
|---|---|
| 原版（日版） | `roms/origin/POKEMON_RUBY_AXVJ00.gba` |
| 日版汉化（流水线产物） | `roms/outputs/POKEMON_RUBY_AXVJ00_translated.gba` |
| 参考（美版汉化） | `roms/translated/宝可梦红宝石美版汉化.gba` |

## 1. 找同位图

- 用 `bot-scene-builder` 生成的同一场景，另跑一次 CN 参考版
  （`--origin`/`--translated` 都指 CN ROM，必要时 `--no-prove`），取与日版同帧；
- 先分层：`python scripts/tilemap/render_layers.py <run> --frame <N> --export-all work/_layers`（一次导出 bg0–3/oam/all，判断要素是 sprite、BG tile 还是纯文本）；
- 再查 OAM：解析 `<N>.oam.bin`（每 8B：attr0/attr1/attr2/attr3），确认是否 OBJ sprite；
- 两侧都找不到 → 再查 palette/window/obj-window，不要直接猜。

## 2. 分类与路线

| 类型 | 判定 | 路线 |
|---|---|---|
| OBJ sprite，尺寸一致 | OAM 命中，CN tileset 与日版同尺寸 | `tiles_patcher` 导入（美版图或整块 tileset）；多 bank 用 `per_sprite_bank`；超槽位走 source 重定位 |
| OBJ sprite，尺寸不一致 | OAM 命中，CN tileset 大小不同 | `scripts/tiles/translate_prerendered.py` 对**日版原图**汉化（`prerendered.json` 条目），再按 sprite 导入 |
| BG tile | BGxCNT/BG map 命中 | **patches/hook**：对照 CN 加载代码，incbin 数据到 ROM 空闲区 + 改指针；禁止 `tiles_patcher` 整图导 BG |
| cells 多 source | meta `compose.type == "cells"` | cells 导入 + source 超槽位重定位；tile 复用时用 `tiles.config.json` 覆盖 |

判定证据（OAM 地址/尺寸、BGxCNT、map 地址）必须写进报告。

## 3. 导入前检查（必做）

- **调色板**：CN 与日版逐字节比较；不同则先做颜色映射，不要硬导；
- **槽位**：`find_lz77_size` 量原槽位；新数据更大时确认走重定位（改指针）；
- **tile 复用**：cells 里 idx 是否重复（两个屏幕格共用一个 tile，内容不同会互相覆盖）；
- **尺寸/布局**：sprite 的 tile 顺序（sprite 优先 vs 行优先）先用导出图与旧采集图逐像素 diff 验证。

## 4. 报告格式（每项资产）

- 资产名、类型（OBJ/BG）、日版地址、CN 地址；
- tileset / map / 指针地址与当前值；
- 调色板地址与是否相同；
- 槽位大小、新压缩大小、是否重定位；
- 采用路线（tiles_patcher sprite / cells / patches / hook）；
- 原图与汉化图路径、验证场景 + 帧号。

## 5. 地址清单与覆盖检查

- 地址记入 `docs/POKEMON_RUBY_AXVJ00/73-非文本UI与预渲染资产汉化路线.md` §10
  清单（一项一行，状态列更新）；
- 队长模型获取地址后逐项做**粗略导入检查**（能导入、能显示、无崩溃即可），
  不要求完整场景；完整逐帧验收交 `scene-verify`。

## 禁止

- 绕过流水线、自写写 ROM 脚本、无端新增导出 ROM；
- 为单张图改 bank/crop 等参数（先查先例：标题/banner 重定位、菜单整块替换、
  顶部 nav_title patch）；
- 没有实测就写“可覆盖/已导入”。
