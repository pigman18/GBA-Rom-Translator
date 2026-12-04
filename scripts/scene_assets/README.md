# 场景图块集采集（日文图片导出）

把 bot 回放里的 VRAM 还原成 `tiles_patcher` 可用的 `compose.type: cells`
preset，用于导出/替换**预渲染**的日文 UI 图（不是文本引擎打印的字）。

## 流程总览

```
bot 场景 → work/.../bot/<scene>/<run>/{origin,translated}/*.{png,vram.bin,pal.bin}
        → harvest_scene_bundle.py（BG + OBJ 合并）
        → emit_scene_presets.py（生成 + 逐条 export 自验）
        → 人工挑图 / 加入 src/util/configs/POKEMON_RUBY_AXVJ00.yaml
        → tiles_patcher export --preset → configs/.../tiles/
        → tiles_patcher import 自检
```

## 1. 先跑 bot 场景

场景脚本在 `bot/scenes/POKEMON_RUBY_AXVJ00/`。需要精确跳图时：

- 用带传送术的存档 `saves/pc_warp.sav`（`pc_box` 同款）。
- 在 `saves/scene_saves.json` 里登记 `"scene": "pc_warp.sav"`，或运行时
  `python bot/run.py POKEMON_RUBY_AXVJ00 <scene> --save bot/scenes/POKEMON_RUBY_AXVJ00/saves/pc_warp.sav`。
- `api.warp{ map = "group:num", x = ?, y = ? }` 的落点必须是**可走格**。
  地图碰撞/对象坐标可从 `tools/pokeruby/data/maps/<Map>/map.json` 与
  `tools/pokeruby/data/layouts/<Layout>/map.bin` 反查：
  `block = u16; collision = (block >> 10) & 3; 0 = 可走`。
- 一个场景只 `warp` 一次（连续第二次会 TIMEOUT）。

本仓库新增的示例：

| 场景 | 目标 | 关键点 |
|---|---|---|
| `gamecorner_slots` | Mauville 游戏厅老虎机 UI（10:3） | 落点 (1,8)，面朝 EAST 对 (2,8) 按 A；先 poke 硬币 500（SB1+0x494） |
| `contest_enter` | Lilycove 大赛报名台（13:4） | 落点 (6,4)，面朝 UP；Lilycove 是 Master 组，队伍无缎带时只能看对话 |
| `contest_run` | Verdanturf 大赛 Normal 组（6:0 → 25:28） | 落点 (5,4)；poke Contest Pass 到 Key Items 第 10 格（SB1+0x5D8=266）后才能报名 |

## 2. 采集 + 合并

```bash
python scripts/scene_assets/harvest_scene_bundle.py \
    --scenes gamecorner_slots,contest_run --frames 24 -o work/scene_bundle
```

产物：

- `work/scene_bundle/bg/catalog.json`、`obj/catalog.json`
- `work/scene_bundle/catalog.json`（合并去重）
- `work/scene_bundle/report.md`（按图块集地址汇总）

## 3. 生成 preset 并自验

```bash
python scripts/scene_assets/emit_scene_presets.py \
    --catalog work/scene_bundle/catalog.json \
    --out work/scene_presets.yaml --verify
```

`emit_scene_presets.py` 会过滤通用地图图块集、整屏区域、找不到调色板的条目，
并对每条 preset 跑一次 `tiles_patcher export`，与 bot 参考裁图逐像素比对。
不一致的条目会被剔除；`work/scene_presets.yaml` 里留下的是通过自验的候选。

> 整屏 UI（如老虎机 240×160）会被 `MAX_AREA_RATIO` 过滤掉，需要人工确认后
> 单独写进 YAML（见 `work/add_slot_preset.py` 的写法）。

## 4. 人工挑图 + 加入正式 YAML

打开 `catalog.json` 里对应 `png` 参考图，确认是**预渲染日文**再收。
加入 `src/util/configs/POKEMON_RUBY_AXVJ00.yaml` 时注意：

- `compose.type: cells`，`cells` 每项 `[col, row, entry]`；
  `entry` 与 GBA BG map 同格式（低 10 位 tile 号、bit12-15 palbank）。
- 调色板是**压缩**的（`compression: lz77/lz77_swap`）时，`palette_size`
  会被解压后大小覆盖；需要按 bank 取色时写 `compose.palette_banks`。
- 没有 `palette_banks` 时 `palette_size` 会被自动检测覆盖（老虎机实测
  指定 160 被自动改成 448，导出仍然逐像素一致）。
- 同一图块集 + 同一屏幕位置的多个 preset 会互相覆盖；不要为同一块 UI
  加两个重叠的 cells preset。需要覆盖不同状态时，把差异格子放到
  额外的行/列（扩大 `compose.height` 与 `crop`），不要重复同一格。

## 5. 导出到正式 tiles 目录

```bash
cd src
PYTHONIOENCODING=utf-8 PYTHONPATH=. python -m util.tiles_patcher export \
    ../roms/origin/POKEMON_RUBY_AXVJ00.gba \
    --preset <preset_id> \
    --config util/configs/POKEMON_RUBY_AXVJ00.yaml \
    -o ../configs/POKEMON_RUBY_AXVJ00/tiles
```

覆盖已有文件前，按 `.cursor/rules/axvj-tiles-edit-bak.mdc` 备份到
`configs/.../tiles/bak/`，命名 `{stem}.{YYYYMMDDHHMM}{suffix}`。

## 6. 导入自检

```bash
cd src
PYTHONIOENCODING=utf-8 PYTHONPATH=. python -m util.tiles_patcher import \
    ../roms/origin/POKEMON_RUBY_AXVJ00.gba \
    ../configs/POKEMON_RUBY_AXVJ00/tiles \
    -o ../work/tiles_import_test.gba
```

每条 preset 应输出 `自校验通过`。若出现 `cells 写回 ...` 后自校验失败，
优先检查 `crop` 与 `cells` 是否匹配、是否有重叠 preset。

## 已知限制

- `emit_scene_presets.py` 只处理能在 ROM 里定位到调色板的条目；
  压缩调色板且 `min(banks) != 0` 的会跳过。
- 动态文字（文本引擎打印的宝可梦名、招式名、对话）不是图块，不要收；
  只收底栏 `せつめい`/`おわる`、标签页 `ぶんぷ` 这类预渲染图。
- OBJ 采集只覆盖精灵图块集；OBJ 的 OAM 位置/缩放不在导出范围内。
