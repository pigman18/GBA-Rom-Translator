# tiles 导出粒度与「日版导出 → CN 导出 → 复制 PNG」流程（2026-12-10 实测）

> 本文只写已实测通过的内容。工具改动在 `src/util/tiles_patcher.py`。

---

## 1. 问题

`configs/POKEMON_RUBY_AXVJ00/tiles` 里部分资产被导出成 192/96/48 张 **8×8**，
一条文字条被切成 4 块，无法编辑。

实测（`77-tiles零散图判定与32x16重导出规格.md`）：这些全是 **OAM 精灵**，
真实单位是 32×16 或 64×32，8×8 是导出时没填 `sprite_size` 造成的。

## 2. 工具改动：sprite_layout（混排尺寸 + 拼接）

一个 tileset 被不同尺寸的 OAM sprite 共用时（48 tile = 64×32 + 32×32），
单一 `sprite_size` 表达不了。新增 `sprite_layout`：

```yaml
sprite_layout:
  - {tile_offset: 0,  tile_w: 8, tile_h: 4, count: 1, bank: 0, merge: true}  # 64×32
  - {tile_offset: 32, tile_w: 4, tile_h: 4, count: 1, bank: 0}               # 32×32
```

给出后优先于 `sprite_size`+`count`，导出/导入都按段处理。

### 2.1 导出粒度 = 可见标签，不是单个 OAM

实测 OAM 引用（`scripts/tilemap/oam_refs.py`）：很多「一条标签」由多个相邻 OAM 拼成，
例如 `0x083B9434` 的 5 条标签各由 4 个 32×16 OAM 并排（dx=32）组成。

按单个 OAM 导出会把一条标签切成 4 张，编辑困难。用段内拼接：

```yaml
sprite_layout:
  # 20 个 32x16 OAM = 5 条 × 4 个，每 4 个拼成一条 128x16
  - {tile_offset: 0,  tile_w: 4, tile_h: 2, count: 12, bank: 0, merge_group: 4}
  - {tile_offset: 96, tile_w: 4, tile_h: 2, count: 8,  bank: 1, merge_group: 4}
```

`merge: true` 用于不同尺寸相邻（64×32 + 32×32 → 96×32）；`merge_group: N` 用于
同尺寸重复（N 个 32×16 → 一条 128×16）。

**不能**把 4 个 32×16 写成 `tile_w: 16, tile_h: 2` 直接读：GBA sprite 的 tile 按
sprite 顺序排列（每个 sprite 内部行优先），宽读会把行错位拼成花屏（实测）。
必须先按 sprite 解码，再横向拼接。

## 3. 流程：两边各自 export，复制 PNG

**核心原则：不手拼图、不猜 bank。** 所有尺寸与 bank 都来自 preset 配置，
而 preset 的取值来自实测（OAM shape/size + VRAM 调色板比对）。

1. **日版 yaml**（`src/util/configs/POKEMON_RUBY_AXVJ00.yaml`）加 preset：
   地址、`sprite_size`/`sprite_layout`、`palette`、`bank_list`、`pointers`。
2. **CN yaml**（`src/util/configs/宝可梦红宝石美版汉化.yaml`）加同名 preset，
   地址/palette 换成 CN 的。
3. 两边各自 export。
4. **把 CN 的 PNG 复制到日版 tiles 目录**（文件名换成日版地址前缀）。
   meta 保持日版导出的（地址、palette、pointer_sources 都是日版的）。
5. 流水线 tiles 阶段导入日版 ROM。

调色板前提：实测 CN 与日版对应 palette **除 index0（透明色）外逐字节相同**，
所以 CN 图在日版 palette 下能正确编码回索引。

## 4. 地址与调色板映射（实测）

| 日版地址 | 内容 | OAM 组成 → 导出图 | 日版 palette | CN 地址 | CN palette |
|---|---|---|---|---|---|
| `0x083B9C3C` | 查找筛选列表彩色条带 | 24 × 32×16 → 6 × 128×16 | `0x083B9BFC` bank0/1 | `0x086B29E0` | `0x08E8B1C4` |
| `0x083B9434` | ポケナビ子界面标题条 | 20 × 32×16 → 5 × 128×16 | `0x083B93F4` bank0/1 | `0x086B5B50` | `0x08E88A28` |
| `0x083B9920` | ポケナビ系统菜单条带 | 12 × 32×16 → 3 × 128×16 | `0x083B9900` | `0x086B6FD0` | `0x08E89958` |
| `0x083BA91C` | ポケモンサーチ/てもちポケモン等 | 8 × 32×16 → 4 × 64×16 | `0x083BA168` | `0x086B24A0` | `0x08E88A68` |
| `0x083BAC04` | 查找结果页标签 | 6 × 32×16 → 3 × 64×16 | `0x083BA188` | `0x086B27A0` | `0x08E8ACE4` |
| `0x083BA1A8` | 主菜单标题「菜单」 | 64×32 + 32×32 → 96×32 | `0x083BA168` | `0x08E88358` | `0x08E88A68` |
| `0x083BA2DC` | 状态子界面标题 | 64×32 + 32×32 → 96×32 | `0x083BA168` | `0x08E89978` | `0x08E88A68` |
| `0x083BA408` | 纪念奖章标题 | 64×32 + 32×32 → 96×32 | `0x083BA168` | `0x086B2F40` | `0x08E88A68` |
| `0x083BA578` | 训练家之眼子界面标题 | 64×32 + 32×32 → 96×32 | `0x083BA188` | `0x086B3100` | `0x08E8ACE4` |
| `0x083BA6A8` | 地图顶部标签条 | 3 × 64×32（已完整） | `0x083BA168` | `0x086B4E70` | `0x08E88A68` |

OAM 位置实测（`scripts/tilemap/oam_refs.py --frame 148/207/250`）：条带类每行 4 个
32×16 且 dx=32 紧邻；标题类 64×32 在 x=0、32×32 在 x=64、y 相同。

### 4.1 `0x083BA408` 的中文图源是 `0x086B2F40`

实测 CN ROM 里有两个 48-tile 块：

- `0x08E8B3A0`：美版原版英文「RIBBONS」（不是汉化图，勿用）
- `0x086B2F40`：汉化组的「纪念奖章」中文图（正确图源）

73 文档 §2.4 里 `scene_086b2f40_000_0_1_64x32`「纪念奖章 · 标题条」就是这块。

### 4.2 `0x087EE9C8` 与 `0x083BAC04` 是两块不同数据

两者文字相同（帅气/美丽/可爱/聪明/强壮），但：

- `0x087EE9C8`：属性图标（23 张 32×16），摘要页招式列表行首，OAM pal=13/14
- `0x083BAC04`：查找结果页标签条（6 张 32×16），search_list 界面 (0,28)(32,28)，OAM pal=1

不是重复导出。

## 5. 验收

### 5.1 产物 ROM 解图

从产物按 `pointer_sources` 的新指针解压，内容均为中文：
筛选列表「帅气/美丽/可爱/聪明/强壮/返回」、地图顶部「丰缘地图/全局视图/放大视图」、
主菜单「菜单」等。

### 5.2 bot 实拍（nav_full 293 对帧）

| 界面 | 帧 | 结果 |
|---|---|---|
| nav_boot | 023 | 主菜单标题「菜单」 |
| map_enter | 070 | 「丰缘地图 全局视图」 |
| cond_enter | 104 | 状态 / 队伍宝可梦 / 查找 / 返回 |
| cond_team | 128 | 雷达图 5 标签（帅气/强壮/美丽/聪明/可爱） |
| cond_search | 148 | 帅气/美丽/可爱/聪明/强壮/返回 |
| search_list | 166 | 左侧「帅气」标签 + 「1号」 |
| trainer_enter | 207 | 训练家之眼 |
| ribbon_enter | 250 | 「纪念奖章」（图源 `0x086B2F40`） |

## 6. 复现

```powershell
# 日版导出
python src/util/tiles_patcher.py export roms/origin/POKEMON_RUBY_AXVJ00.gba `
  --preset <id> --config src/util/configs/POKEMON_RUBY_AXVJ00.yaml -o work/_jp_export

# CN 导出
python src/util/tiles_patcher.py export "roms/translated/宝可梦红宝石美版汉化.gba" `
  --preset <id> --config src/util/configs/宝可梦红宝石美版汉化.yaml -o work/_cn_export

# 复制 CN PNG 到日版 tiles 目录（文件名换日版地址前缀），保留日版 meta
# 然后跑流水线
python -m meowth full roms/origin/POKEMON_RUBY_AXVJ00.gba --seed-only --target zh-Hans -o roms/outputs
```

## 7. 已知边界

- LZ77 重压缩字节与原版不同（压缩器实现不同），所以「导出→原样导入」不保证
  ROM 字节零差异；验收看**解压内容**与**实拍画面**，不看 ROM 字节。
- `sprite_layout` 只用于混排；单一尺寸仍走 `sprite_size` + `count` + `bank_list`。
