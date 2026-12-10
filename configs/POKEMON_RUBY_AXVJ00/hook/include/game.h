/* AXVJ patch ??? ? ?? / Win ?? / ?????
 * PrintNextChar ≈ pokeruby PrintNextChar
 */
#ifndef GAME_H
#define GAME_H

#include <stdint.h>

#define LANGUAGE_JAPANESE          1u
#define CHS_GLYPH_ADVANCE_JP_PX    8u
// <<<GEN_ADDR>>>
/* Auto-generated from game_addrs.asm by scripts/font/gen_game_h_from_addrs.py.
 * Do not edit by hand. Change the address in game_addrs.asm; `; C:` marker
 * on the equ line sets the ADDR_* macro name. */
#define ADDR_BATTLE_IF_GFX                 0x02020004u
#define ADDR_BUG36_LABEL_PTRS              0x087FFF00u
#define ADDR_CALL_VIA_R2                   0x081B12DCu
#define ADDR_CHS_PITCH_CTRL                0x0203FF80u
#define ADDR_CHS_PITCH_SLOTS               0x0203FF90u
#define ADDR_COPY_GLYPH_1BPP_4BPP          0x08003830u
#define ADDR_COPY_GLYPH_2BPP_4BPP          0x080038A0u
#define ADDR_DESC_MAP_PTRS                 0x0835058Cu
#define ADDR_DEX_TEXT_UNKNOWN_POKE         0x083E9688u
#define ADDR_DRAW_INITIAL_DOWN_ARROW       0x08003F4Cu
#define ADDR_DRAW_INITIAL_DOWN_ARROW_BODY  0x08003DACu
#define ADDR_FONT_CHS_MIDDLE               0x09320000u
#define ADDR_FONT_CHS_NORMAL               0x09000000u
#define ADDR_FONT_CHS_SMALL                0x09100000u
#define ADDR_FONT_CHS_SYM                  0x091E0000u
#define ADDR_FONT_FUNC_TABLE               0x081BB3ACu
#define ADDR_FONT_SUBTABLE                 0x081BB3BCu
#define ADDR_FONT_TYPE1_MAP                0x081B34A8u
#define ADDR_GAME_BIN                      0x08800000u
#define ADDR_GET_GLYPH_TILE_PTRS           0x08003730u
#define ADDR_GLYPH_ALLOC_NEXT              0x0203FFF8u
#define ADDR_GLYPH_PAGE_CURTAB             0x0203FFD2u
#define ADDR_GMENU                         0x03000618u
#define ADDR_INIT_WINDOW_TILE_DATA         0x08002A50u
#define ADDR_MENU_BLANK_WINDOW_RECT        0x0806F1D8u
#define ADDR_MENU_PRINT_TEXT               0x0806F16Cu
#define ADDR_OPT_FG_COLOR                  0x0203FFD1u
#define ADDR_OPT_PALETTE_OVERRIDE          0x0203FFD0u
#define ADDR_PLAY_BGM                      0x080724ACu
#define ADDR_PLAY_SE                       0x080724CCu
#define ADDR_POCKET_LABEL_PTRS             0x087FFF80u
#define ADDR_POCKET_PARAMS                 0x087FFF94u
#define ADDR_POKENAV_BLK_PTR               0x083B4BACu
#define ADDR_POKENAV_TIP_TABLE0            0x083B8F24u
#define ADDR_POKENAV_TIP_TABLE1            0x083B8F40u
#define ADDR_POKENAV_TIP_TABLE2            0x083B8F4Cu
#define ADDR_PRINT_GLYPH_TM1_ORIGIN        0x0800360Cu
#define ADDR_STRING_FILL                   0x080046F8u
#define ADDR_SUMMARY_PRINT_TRAINER_MEMO    0x0809D03Cu
#define ADDR_TEXT_CLEAR_WINDOW             0x08003BA8u
#define ADDR_TE_LIST_NEED_BLANK            0x0203FF8Cu
#define ADDR_UPDATE_TILEMAP                0x080036DCu
// <<<GEN_ADDR_END>>>
/*
 * 现行唯一中文编码：内联 `F7 00 hi lo`（4 字节/字），解析见
 * PrintNextChar_hook.c 的 PrintNextChar_Hook / text_draw.c 的 GetStringWidth。
 * 0x08810000 / 0x08820000 两段已归还为空闲（产物里是 FF 填充），
 * 需要新的固定 VMA 数据区时可用。
 */
/* Sym punct bank (9×64B), after Small @ 0x09100000+0xE0000.
 * Font3 layout: upper+lower 8×8 @4bpp-index (0/E/F), NOT 16×16 2bpp.
 * Inject hex = JP PCS (00 space, 37。 3A、 3B， 3C！ 3D？ 3E： …);
 * PrintNextChar draw_chs_pcs: Sym/blank/JP-via-CHS → same DrawGlyph. */
#define SYM_GLYPH_BASE             0x36u
#define SYM_GLYPH_COUNT            9u
/* Legacy single-slot (unused by hook; kept for docs/config). */
/* Pitch slot table: ctrl @ FF80 (16B), slots[8] @ FF90 (64B). */
/* DrawOptionMenuChoice 选中调色板覆盖（避开 FFF0/F7F8） */
#ifndef OPT_FG_SELECTED
#define OPT_FG_SELECTED     8u
#endif
#ifndef OPT_FG_UNSELECTED
#define OPT_FG_UNSELECTED   0u
#endif

/* ---- pokeruby text.c 对齐的类型（字段名与官方一致）----
 * 官方 DrawGlyphTile_UnshadowedFont/ShadowedFont(struct GlyphTileInfo *)；
 * CHS 路径 colors 未用（重映射走官方 CopyGlyph*To4bpp），保留字段对齐。 */
struct GlyphTileInfo {
    uint8_t textMode;      /* 官方 win->textMode；CHS 路径未用 */
    uint8_t startPixel;    /* (left+cursorX)&7 相位 */
    uint8_t width;         /* 本趟列宽（8 或 4）*/
    uint8_t *src;          /* 32B tile 数据（upper 或 lower）*/
    uint32_t *dest;        /* VRAM tile 目的 */
    uint32_t *colors;      /* 官方 sGlyphBuffer.colors；CHS 未用 */
};

struct GlyphBuffer {
    uint32_t pixelRows[16]; /* 0-7 左 tile，8-15 右 tile（spill）*/
    uint32_t background;
    uint32_t colors[16];
};

/* Hook3 伪 glyph 编码（bit15=右半，bits0-14=gidx）已随 CHS 解压收编至
 * src/chinese_text.c（内部专用）。 */

#define WIN_TEMPLATE        0x00
#define WIN_STATE           0x04
#define WIN_DOWN_ARROW_COUNTER 0x06  /* 等 A 箭头动画计数（原 P05 跳板 strh [r0,#6] 同源） */
/* AXVJ TextPrinter 布局（偏移固定于 ROM；括号内为 pokeruby struct Window 语义名）：
 * +0x0A textMode(FontFuncTable 索引)  +0x0B fontNum  +0x10 text  +0x14 textIndex
 * +0x16 tileDataStartOffset(TILE_BASE)  +0x18 tileDataOffset(TILE_OFFSET)
 * +0x1A cursorX  +0x1B cursorTileX(AXVJ 特有 tile 列游标)  +0x1C cursorY  +0x1D cursorTileY
 * Colors are C/D/E only — do NOT alias fontNum as COLOR_B (that caused
 * dual-path / wrong glyph fetches). */
#define WIN_TEXTMODE        0x0A
#define WIN_FONTNUM         0x0A  /* legacy alias = textMode */
#define WIN_FONTNUM_REAL    0x0B
#define WIN_DELAY           0x09  /* FC 08 Pause 的节拍计数（sub_8003110 反汇编定案） */
#define WIN_COLOR_C         0x0C
#define WIN_COLOR_D         0x0D
#define WIN_COLOR_E         0x0E
#define WIN_PALETTE         0x0F
#define WIN_TEXT_PTR        0x10
#define WIN_TEXT_INDEX      0x14
#define WIN_TILE_BASE       0x16
#define WIN_TILE_OFFSET     0x18
#define WIN_CURSOR_X        0x1A
#define WIN_CURSOR_TILE_X   0x1B
#define WIN_CURSOR_Y        0x1C
#define WIN_CURSOR_TILE_Y   0x1D
/* WindowTemplate（win_template 指向）：+0x0C tileData +0x10 tilemap（NULL=缓冲直绘） */
#define TPL_TILE_DATA       0x0C
#define TPL_TILEMAP         0x10
/* JP RenderTextHandleBold (0x08002CC0): dest buffer ptr (FontFunc[2] blit). */
#define WIN_TILE_DATA       0x20

/* eBattleInterfaceGfxBuffer (AXVJ literal). Docs/ref only — gate is textMode==2. */
#define BATTLE_IF_GFX_SIZE  0x1000u

/* ---- 行相位表（2026-08-25 反汇编定案的最小状态）----
 * 原生 tm1 writer 只推 win[0x1B]（0x0800360C 实证），不维护任何像素相位；
 * 12px 步进的半列相位必须自存。表落 0x0203FF80-FFCF（多轮验证安全区；
 * 0x0203FFD2 起为游戏数据区，严禁占用——旧页表死机根因）。
 * key = 行指纹（TILE_BASE^CURSOR_Y^CURSOR_TILE_Y^template^stream），
 * 换行/换流自动换 key = 相位自动归零；失配检测（cursor 回退/跳列）防重印错位。 */
#define CHS_PHASE_COUNT 8u
struct ChsPhase {
    uint16_t key;    /* +0 行指纹（PitchKey） */
    uint16_t px;     /* +2 行内已绘像素（相位 = px&7） */
    uint8_t  tx0;    /* +4 行首表项列（失配检测锚点） */
    uint8_t  adv12;  /* +5 保留（旧失配期望值用；现期望 = tx0+(px>>3)） */
    uint8_t  scr_org;/* +6 B3 本流 scratch 带首（带内偏移） */
    uint8_t  scr_next;/* +7 B3 本流下一分配偏移（带内偏移） */
};                    /* 8B × 8 = 64B @ ADDR_CHS_PITCH_SLOTS(0x0203FF90)
                       * → 至 0x0203FFCF，实证安全区（0x0203FF80-FFCF）之内 */
                      /* gen 字节 @ ADDR_CHS_PITCH_CTRL(0x0203FF80)，LRU 驱逐 */

/* =====================================================================
 * 字体度量（2026-11-10 方案B 重写定案）
 * ---------------------------------------------------------------------
 * 硬件容器不变：16×16 槽 / 128B / 4bpp，顺序 TL(0) BL(32) TR(64) BR(96)。
 * 半字节序 **低半字节=左像素**（标准 GBA 4bpp）。实测取证：
 *   解码 work/.../PokeRSFontChsNormal.bin 第 99 号（「宝」）低半字节才是
 *   宀+王；按高半字节读会得到整体横移半像素的糊影 —— 旧 text_render.c
 *   的 tile_get_px/put_px 正是按高半字节读，是重影/粘连的直接根因。
 *
 * 三档字形（与 translate/font.config.json 的 ink/pad_top 必须逐项一致）：
 *   Normal 12×12 @pad3   advance 12   ← 常规对话/菜单/说明（墨迹 11px，跨 2 列）
 *   Middle  9×11 @pad2   advance 12   ← fc 06 05 中号
 *   Small   9×9  @pad6   advance 10   ← 队伍/战斗顶栏等小字（跨 2 列）
 *   Native  8×16 @pad0   advance 8    ← 原版假名/数字/符号（1bpp→4bpp）
 *
 * ── Small 步进 8 → 10（2026-11-24）──────────────────────────────────
 * 照抄 12px 的跨列方案：12px 墨迹 11px + 步进 12，跨 2 列工作正常
 * （诊断日志 t0 间隔 2，如 97→99，靠 grid_load 的 phase 挑回保留上一字右缘）。
 *
 * 之前 8px 步进失败的真正原因不是 tile 机制，而是**字库墨迹只有 8px**：
 * sx=8 那一列本身是空的，p1 无内容可写，看起来像「第 9 列丢了」。
 * 现在墨迹改 9px（Unifont 16x16 经 OR 降采样），sx=0..8 都有笔画。
 *
 * Normal 12 % 8 = 4，存在 0/4 二相周期；Small 10 % 8 = 2，四相 0/2/4/6。
 * 相位由 grid_phase_adv 从串首重扫累计宽度算出（&7），
 * 不靠 tile 列反推，所以非 8 倍数的步进天然支持。
 * ===================================================================== */
#define CHS_GLYPH_ADVANCE_PX 12
/* ── Small 步进 10 → 9（2026-11-24，BUG-12 定案）──────────────────────
 * 火红汉化版实测（本工程 bot 采集，非估算）：
 *   队伍「喷火龙」：墨迹 9px 宽 / 10px 步进（9 墨 + 1 空）
 *   战斗「哈克龙」：墨迹连成 27px 三段 = 每字 9px / **9px 步进（零空隙）**
 * 血条名字区（eBattleInterfaceGfxBuffer 0x520 起）是按 8px 单元排布的：
 *   0x180 字节 = 6 个 64B 单元，每单元 8px 宽 × 16px 高。
 * adv=10 时 phase 四相 0/2/4/6，phase=6 会算出 delta=2 → rel 跳格、
 * 第 4 个字丢失（实测数据见下方注释表）。adv=9 时 phase 八相 0..7，
 * delta 在 phase 0..7 中只有最后一个才 =2：
 *   相位累进（&7）：字 N 的起点 = (N * 9) & 7
 *     N=0→0  N=1→1  N=2→2  N=3→3  N=4→4  N=5→5  N=6→6  N=7→7  N=8→0
 *   delta = (phase + 9) >> 3：phase 0..6 → 1，phase 7 → 2
 *   ⇒ 只有**第 8 个字**（N=7）才会算出 delta=2。
 *
 * ★ BUG-17 之后名字上限从 3 字放宽到 5 字（hook A 的截断字节数 12→20），
 *   5 字仍远小于第 8 字，所以 adv=9 的「不跳格」前提依然成立。
 *   容量核算：5 字 × 9px = 45px → ceil(45/8) = 6 单元，正好用满 0x180。
 *   ⇒ adv=9 与 8px 单元自洽，且与火红战斗的紧凑排列一致。 */
/* Small 步进 = 10px，墨迹宽 = 9px（2026-11-25 逐像素实测官方汉化版确认）。
 *
 * ★ 这是**实测值**，不是从反汇编推的。反汇编里只看得到 `cursorX += 8`，
 *   但那只是增量的一部分；照它改成 8 会让字挤成一团（已实测翻车）。
 *
 * 实测方法与数据（两个独立来源互相印证）：
 *   1) 官方汉化 ROM 战斗界面敌方名字（bot battle_scent 的 origin/041 帧）
 *      → 字形区段 (20,28) (30,38) (40,48)：每字宽 9px、pitch 10px
 *   2) 用户提供的官方汉化队伍截图（落雷兽）
 *      → 字形区段 (20,28) (30,38) (40,48)：每字宽 9px、pitch 10px
 *
 * 字库侧也自洽：官方 Small bin 主墨 x_min=0（6514/7006 槽）、
 * x_max=8（6667/7006 槽）→ 主墨横跨 x0..x8 = **9px**；
 * 阴影再占 x9 → 合计 10 列。故 ink_w=9 读全主墨、adv=10 留 1px 阴影位。
 *
 * 历史教训（勿重犯）：
 *   · adv=9 时 density 略紧，5 字名会因 ncols=2 触发行尾保护而丢末字
 *   · adv=8 时字会被压在一起、完全不可读（实测已确认）
 *   · font.config.json 里 Small 的 "advance": 10 本来就是对的，别再去改它 */
#define CHS_GLYPH_ADVANCE_SMALL 10
#define CHS_CHAR_HEIGHT_PX   12
#define CHS_LINE_FEED_PX     16
#define CHS_CELL_BYTES       128

/* 墨迹盒（相对于 16 高槽）：宽高 + 起始行
 *
 * ★ Normal / Small 的实际值是**逐槽扫描官方字库**得出的，不是估算：
 *     Normal @0x090001A0（7006 槽）：主墨宽 11px / 6486 槽，
 *             含阴影 12px / 6486 槽；主墨行 y2..y12
 *     Small  @0x090DB0A0（7168 槽）：主墨宽 9px / 6484 槽，
 *             含阴影 10px / 6484 槽；主墨行 y6..y14
 */
#define CHS_INK_NORMAL_W     12
#define CHS_INK_NORMAL_H     12
/* Normal 起始行 = 2（官方实测主墨 y_min=2）。
 * 原值是 3，会让整字比官方低 1px —— 读区变成 y3..y14，顶行被裁、底下多读空白。 */
#define CHS_INK_NORMAL_TOP   2
#define CHS_INK_MIDDLE_W     9
#define CHS_INK_MIDDLE_H     11
#define CHS_INK_MIDDLE_TOP   2
/* Small：官方反汇编 width=8（90000bc: movs r0,#8 / strb r0,[r1,#2]），
 * 所以 **ink_w = 8**，只画 x0..x7。
 *
 * 注意字形数据本身更宽：官方 bin 主墨到 x8、阴影到 x9。
 * 但官方自己按 width=8 绘制，x8/x9 本来就不画 —— 我们照做才是等价。
 *
 * ink_w 为什么不能取 9/10（实测+离线模拟双重确认）：
 *   ink_w=9 ⇒ ncols=(0+9+7)>>3=2 ⇒ 多占一列 tile；而 x8 落在 p1[0]，
 *     下一字 phase=0 起点同为该列、其 p0 全量覆写 ⇒ x8 必被抹掉，
 *     却仍触发 ncols=2 的行尾保护 ⇒ 末字整字丢失。
 *   ink_h=10 保留：主墨 9 行(y6..14) + 阴影 1 行(y15)。
 *   pad=6 保留：官方主墨 y_min=6。 */
#define CHS_INK_SMALL_W      9
#define CHS_INK_SMALL_H      10
#define CHS_INK_SMALL_TOP    6
#define CHS_INK_NATIVE_W     8
#define CHS_INK_NATIVE_H     16
#define CHS_INK_NATIVE_TOP   0
#ifndef CHS_MODE2_PITCH12
#define CHS_MODE2_PITCH12 0
#endif
/* FE/FB newline：换行改 CURSOR_TILE_Y → 行相位 key 变化 = 相位自动归零；
 * tm0 线性区跨行补偿（+2 tile）由 text.c PrintGlyph_TextMode0 的
 * 新行信号（PhaseBind 新绑/失配重锚）承担。 */
#ifndef CHS_LINE_FEED_PATCH
#define CHS_LINE_FEED_PATCH 1
#endif

#define CHS_WRITE_AUTO    0
#define CHS_WRITE_GRID    1
#define CHS_WRITE_FOOTER  2
#define CHS_WRITE_LINEAR  3
#define CHS_WRITE_SLOT    4

/* Shared low UI icon tiles (AXVJ JP) — Chinese Mode2/Linear must not blit here.
 * - Dex list No/ball: 0x1FC..0x1FF (CreateMonDexNum / CreateCaughtBall)
 * - Summary A/B prompt icons: 0x1E8..0x1FB
 * Remap into US dex range 0x3E8.. — unused on JP for these screens.
 *
 * PSS B 图标字模（AXVJ PlaceTextTile(5/6)→0x200+tile*2，无 +0x80）：
 * 0x20A..0x20D。Mode2 lower=idx+30 可落到此处（gdb：u=0x3EE l=0x20C）。
 * 只护这 4 格、且仅 PSS（见 scene_remap_tile）；勿映整段 0x206..0x21D——
 * 会误伤开始菜单/队伍「携带物品」等正当 Mode2 lower。 */
#define CHS_UI_ICON_TILE_LO     0x1E8u
#define CHS_UI_ICON_TILE_HI     0x1FFu
#define CHS_UI_ICON_TILE_ALT    0x3E8u
#define CHS_PSS_B_VRAM_LO       0x20Au
#define CHS_PSS_B_VRAM_HI       0x20Du
#define CHS_PSS_B_VRAM_ALT      0x3E0u
/* Aliases kept for call sites / docs */
#define CHS_DEX_UI_TILE_LO      CHS_UI_ICON_TILE_LO
#define CHS_DEX_UI_TILE_HI      CHS_UI_ICON_TILE_HI
#define CHS_DEX_UI_TILE_ALT     CHS_UI_ICON_TILE_ALT
/*
 * Menu ▶ (0xEF): fixed pair in-charblock (<0x200), below UI icons 0x1E8.
 * Do NOT use 0x3E4 (screenblock stomp) or remap CHS → 0x1D0 (summary 串字).
 * ALT 曾用 0x168：能力页 Mode2 (27,11) 正当字模址，经验行 y=14 的 lower
 * (idx+30→0x1E0) 被映到 0x168 → 速度「２０」叠进经验「１７２０」末两字
 * （gdb 2026-08-27 UTM l=0x0168/0x0169）。改到 0x3E6（图标 ALT 0x3E8 前两格）。
 * 能力页本身跳过本 remap（0x1E0 是其 Mode2 字模，不是 ▶）。
 */
#define CHS_MENU_CURSOR_TILE        0x1F0u
#define CHS_MENU_CURSOR_TILE_HI     0x1F1u
#define CHS_MENU_CURSOR_TILE_ALT    0x3E6u

/* ---- 场景布局常量（曾被 game.h 生成块整段覆盖丢失，从 3ccda5f 恢复）----
 * 消费方：src/text/text_scene.c（认窗 / Mode2 栅格 / 线性地板）。
 * 改动前先确认对应 gdb 实证，勿凭猜。 */
#define CHS_TILE_GRID_W         30
#define CHS_TILE_POOL_END            0x180
#define CHS_LINEAR_STICKY_END        0x60
#define CHS_MENU_LINEAR_FLOOR        0x100
/* Shop/bag item rows: Linear (not Mode2). ▶ via DrawMenuCursorEF. */
#define CHS_SHOP_LIST_LINEAR_FLOOR   0x100
#define CHS_SHOP_DESC_LINEAR_FLOOR   0x228
#define CHS_SHOP_DESC_POOL_END       0x2D0
#define CHS_MODE2_FOOTER_BAND        0x100
/* Far from MENU_BAND 0x17A and UI icons 0x1E8 — party DoWhat vs 查看能力 串台 */
#define CHS_MODE2_PARTY_FOOTER_BAND  0x2A0
#define CHS_MODE2_MENU_BAND          0x17A
#define CHS_PARTY_FOOTER_LINEAR_FLOOR 0x2C0
#define CHS_MODE2_ORIGIN_SHOP        2
#define CHS_MODE2_ORIGIN_MENU        0x20
#define CHS_SHOP_LIST_LEFT           14
/* AXVJ gMenu @ IWRAM — InitMenu(left, top, n); Redraw prints ▶ */
#define GMENU_LEFT                   0u
#define GMENU_TOP                    1u
#define GMENU_MAX_MINUS_1            4u
#define CHS_SHOP_DESC_TOP_PX         0x68
#define CHS_SHOP_DESC_TOP_TILE       13
#define CHS_PARTY_MENU_LEFT          20
#define CHS_PARTY_MENU_TOP           13
#define CHS_PARTY_FOOTER_TOP_TILE    17
#define CHS_PARTY_FOOTER_TOP_PX      (17 * 8)

/* PSS 能力/详情数值窗（tm1+font3+cb2,tilemap=0x0600F000；gdb 081BB5BC） */
#define CHS_SUMMARY_TEMPLATE         0x081BB5BCu
/* Battle BG text tile bases — remap 禁区识别（勿踩 0x1E8 图标） */
#define CHS_BATTLE_DIALOG_BASE_LO 0x90
#define CHS_BATTLE_TEXT_BASE_LO 0x190
#define CHS_BATTLE_TEXT_BASE_HI 0x1C0 /* exclusive; covers 0x190 and 0x1B8 */
#define CHS_BATTLE_FIXED_BASE   0x280
#define CHS_FONT_GLYPH_MAX      7168
/* F7 00 hi lo：唯一的汉字内联编码，4 字节/字。
 * 第二字节恒 0 —— 用于和残留的 0x01 0xF7（旧全角空格）区分。
 * 不用裸 F7 3 字节：会与文本区外/代码段的裸 0xF7 混淆。
 * 见 docs/PROTOCOL_CURRENT.md §4。 */
#define CHS_GLYPH_F7            0xF7u
#define CHS_GLYPH_F7_OP         0x00u
#define CHS_GLYPH_LEN           4u     /* 含前缀的整字字节数 */
#define CHS_GLYPH_IS_F7(p)      ((p)[0] == CHS_GLYPH_F7 && (p)[1] == CHS_GLYPH_F7_OP)
#define PCS_CTRL_BASE           0xFAu   /* FA~FE 控制码基 */

#define FONT_NORMAL_UNSHADOWED  0
#define FONT_NORMAL_SHADOWED    3

typedef uint8_t TextPrinter;

static inline uint8_t  win_u8(const TextPrinter *w, unsigned off)  { return w[off]; }
static inline uint16_t win_u16(const TextPrinter *w, unsigned off)
{
    return (uint16_t)(w[off] | (w[off + 1] << 8));
}
static inline uint32_t win_u32(const TextPrinter *w, unsigned off)
{
    return (uint32_t)w[off]
         | ((uint32_t)w[off + 1] << 8)
         | ((uint32_t)w[off + 2] << 16)
         | ((uint32_t)w[off + 3] << 24);
}
static inline void win_set_u8(TextPrinter *w, unsigned off, uint8_t v) { w[off] = v; }
static inline void win_set_u16(TextPrinter *w, unsigned off, uint16_t v)
{
    w[off] = (uint8_t)(v & 0xFF);
    w[off + 1] = (uint8_t)(v >> 8);
}
static inline void win_set_u32(TextPrinter *w, unsigned off, uint32_t v)
{
    w[off] = (uint8_t)(v & 0xFF);
    w[off + 1] = (uint8_t)((v >> 8) & 0xFF);
    w[off + 2] = (uint8_t)((v >> 16) & 0xFF);
    w[off + 3] = (uint8_t)((v >> 24) & 0xFF);
}
static inline uint8_t *win_template(TextPrinter *w)
{
    /* ROM 模板偶为 |1；读字段前必须清 Thumb 位 */
    return (uint8_t *)(uintptr_t)(win_u32(w, WIN_TEMPLATE) & ~1u);
}

typedef void (*chs_fn3)(void *a0, uint32_t a1, uint32_t a2);
typedef void (*chs_fn5)(const void *src, void *dst, uint32_t c, uint32_t e, uint32_t d);

static inline void UpdateTilemap_Origin(TextPrinter *win, uint16_t upper, uint16_t lower)
{
    uint8_t ov = *(volatile uint8_t *)ADDR_OPT_PALETTE_OVERRIDE;
    if (ov != 0u)
        win_set_u8(win, WIN_PALETTE, ov);
    ((chs_fn3)(ADDR_UPDATE_TILEMAP | 1u))(win, upper, lower);
}

/* 原生 UpdateTilemap 会推进 win[0x1A]（窗左缘，Init 后恒定）。
 * CHS 两趟 pass1/pass2 共用 map_tx；若让 curX 漂移，表项格=(curX+curTX) 错位 → 竖条花屏。 */
static inline void UpdateTilemap_PreserveCursorX(
    TextPrinter *win, uint16_t upper, uint16_t lower)
{
    uint8_t saved_cx = win_u8(win, WIN_CURSOR_X);

    UpdateTilemap_Origin(win, upper, lower);
    win_set_u8(win, WIN_CURSOR_X, saved_cx);
}

/* 原生 tm1 等宽打印（PCS 专用分发）：FontSubTable[fontNum](win, glyph) 写
 * 预渲染字体 tile 表项（font0/3 = base+2*glyph；font1/4 = base+FontType1Map）
 * + [win+0x1B](cursorTileX)+=1。零像素绘制、零池分配。 */
static inline void PrintGlyph_TextMode1_Origin(TextPrinter *win, uint32_t glyph)
{
    typedef void (*fn_t)(void *, uint32_t);
    ((fn_t)(ADDR_PRINT_GLYPH_TM1_ORIGIN | 1u))(win, glyph);
}
static inline void CopyGlyph2bppTo4bpp_Origin(
    const void *src, void *dst, uint32_t c, uint32_t e, uint32_t d)
{
    ((chs_fn5)(ADDR_COPY_GLYPH_2BPP_4BPP | 1u))(src, dst, c, e, d);
}

typedef void (*chs_fn4)(const void *src, void *dst, uint32_t a, uint32_t b);

static inline void CopyGlyph1bppTo4bpp_Origin(
    const void *src, void *dst, uint32_t fg, uint32_t bg)
{
    ((chs_fn4)(ADDR_COPY_GLYPH_1BPP_4BPP | 1u))(src, dst, fg, bg);
}


/* Hook3（P02）已于 2026-08-24 移除：CHS 字模取址收归 src/chinese_text.c
 * DecompressGlyph_Chinese；原生 GetGlyphTilePointers@0x08003730 不再订址，
 * 由 GetGlyphTilePointers_Origin 直调原版。 */

/* 地名弹窗居中（src/map_name_popup/MapNamePopup_hook.c；P04 挂 0x0809F67E）：按本引擎真实步进
 * （空白/字面量 8px、汉字 12px）算居中起点。MenuPrint 的 left 是**格数**
 * （8px/格，Text_InitWindow 内 win->left = 8*left）；返回居中追加格数
 * （四舍五入，残差 ≤4px），0=维持原生位置。只读缓冲区，不改写。
 * ROM 补丁严禁占 r0（native mov r0,sp 的缓冲区指针必须原样进 C）。 */
uint32_t MapNamePopup_CalcLeftPx(const uint8_t *buf);
/* 文本流像素宽度（实现在 text_draw.c，纯工具无 hook）：遍历到
 * 0xFF 或 max_bytes；`F7 00 hi lo` 汉字 12px、其余字面量/空白 8px、
 * FA~FE 控制码 0px。供地名弹窗等需要真实渲染宽度的场景复用。 */
uint32_t GetStringWidth(const uint8_t *buf, uint32_t max_bytes);
/* （原 P24 InitWindowTileData 分区器钩子已于 2026-08-25 随页游标表移除：
 *  页表落 0x0203FFD2 游戏数据区，为背包/队伍死机根因。） */

/* 场景布局门控 → include/text_scene.h + src/text/text_scene.c */

/*
 * AXVJ GetGlyphTilePointers @ 0x08003730 is 4-arg (JP ROM; language baked
 * into sFonts[fontNum]):
 *   void GetGlyphTilePointers(u8 fontNum, u16 glyph, u8 **upper, u8 **lower);
 * pokeruby US has an extra language arg — do NOT pass LANGUAGE_JAPANESE here
 * or r1 becomes glyph=1 and r2 is treated as a pointer → blank text.
 */
static inline void GetGlyphTilePointers_Origin(
    uint8_t font_num, uint16_t glyph,
    uint8_t **upper, uint8_t **lower)
{
    typedef void (*fn_t)(uint32_t, uint32_t, uint8_t **, uint8_t **);
    ((fn_t)(ADDR_GET_GLYPH_TILE_PTRS | 1u))(
        font_num, glyph, upper, lower);
}

/* Fonts 0/1/2/6 = 1bpp (8B/tile); 3/4/5 = shadowed 4bpp-index (32B/tile). */
static inline int FontIsShadowed(uint8_t font_num)
{
    return font_num >= 3u && font_num <= 5u;
}

#endif /* GAME_H */
