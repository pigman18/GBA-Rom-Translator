/* SummaryScreen_NameLayoutTiles_hook — 摘要左栏「种族名 + 性别」行（仿美版三行布局）
 *
 * 2026-12-05 起左栏按美版排成三行（参考用户给的美版汉化截图）：
 *   A 行 y96  : 昵称（12px，left=1 = x8；Lv 已移到 C 行）
 *   B 行 y112 : 「/」+ 种族名（left=1 斜杠、left=2 名字 = x8/x16）
 *   C 行 y128 : 球（OAM，y 120→136）+「Lv」(patch 直画，x24) + 等级数字
 *               (x32) + 性别（数字后空一格；♂/♀ 保持原版颜色 0x0B/0x0C）
 * 紫色面板由 SummaryPanel_ExtendBg3 同步延长 3 格到 y151；
 * 页面开场任务 0x0809D7E4 会把 BG3 ty17..20 刷成棕色，任务返回后
 * 由 [S07] 的 SummaryTask_After 再补画一次（见 hooks_origin.s）。
 *
 * origin（AXVJ @ 0x0809D230..）：
 *   PrintColored(name, 4, 14)                 ; 物种名（本工程改 left=2 且指中文表）
 *   gender_left = StringLength(name) + 4      ; 8px 字节格，中文名会推出面板
 *   PrintGender(mon, gender_left, 14)
 * 订址桩从 bl StringLength（0x0809D256）起接管，直接跳到函数尾：
 *   ① 先在 B 行 left=1 印一个半角斜杠（PCS 0xBA，8px），与美版「/种族名」一致；
 *   ② C 行的等级数字/性别**不走文字引擎**，直写 BG0 map + VRAM 专用字模池：
 *      row16/17 = band0，与页标题共用字模，走引擎会被标题重绘覆盖；
 *      详见下面 put_line_c_glyph 的注释。每列一个 8×16 字形。
 *   蛋页不走本钩子（0x0809C3AA 的蛋分支直接跳过 0x0809D230），这里仍先清
 *   C 行再按 mon+0x13 判蛋返回，作为兜底。
 * D230..D254（物种名表寻址，patch-table 会改）与 D274 基址字面量不动。
 * 只读、只画，不写回存档。
 */
#include "game.h"

typedef void (*print_name_t)(const uint8_t *str, uint32_t color,
                             uint32_t left, uint32_t top);
typedef uint32_t (*get_mon_data_t)(void *mon, uint32_t field);
typedef uint32_t (*get_mon_gender_t)(void *mon);

/* B 行斜杠：PCS 单字节 0xBA = '/'（8px，原版字模，PrintNextChar 的 PCS 路径） */
static const uint8_t s_slash_str[] = { 0xBAu, 0xFFu };

#define PRINT_NAME   ((print_name_t)(0x080F40E0u | 1u))
#define GET_MON_DATA ((get_mon_data_t)(0x08039F24u | 1u))
#define GET_GENDER   ((get_mon_gender_t)(0x0803987Cu | 1u))

#define SLASH_COLOR  0x0Du
#define LINE_B_TOP   0x0Eu   /* y112：种族名/斜杠行 */

/* ─────────────────────────────────────────────────────────────────────
 * C 行（y128）等级数字 + 性别：**直写 BG0 tilemap + VRAM**，不走文字引擎。
 *
 * 为什么不能走引擎：本引擎按屏幕位置分配字模 tile（band = row&7）。
 * C 行 y128 = tilemap row16 → band 0，与页首标题「宝可梦能力」共用同一组
 * band0 字模 tile（5..20）。而标题是在左栏之后才画的：我们这趟写进去的
 * 数字字形，随后就被标题重绘覆盖，且 row16 的表项仍指向那几格 ⇒ 屏上
 * C 行显示成标题的汉字（实测「梦信…」），等级看不见。
 * （两次 PrintName 也不行：row>=16 的 index==0 清屏会让同一行两趟互相抹除。）
 *
 * 直写方案：把原版 font3 的 8×16 字形（0x081B6D2C）拷进一段摘要页全空、
 * 无人引用的 VRAM tile（0x212..0x229，GDB/VRAM 双证 origin/translated 均空），
 * 再把 BG0 文本层 row16/17 的 tx4..8 指向这些 tile。与标题零共享。
 * ───────────────────────────────────────────────────────────────────── */
#define BG0_TEXT_MAP   ((volatile uint16_t *)0x0600F000u) /* BG0CNT map base 30 */
#define VRAM_TILE_ADDR 0x06008000u    /* BG0CNT char base 2 → 0x8000 */
#define JP_FONT3_ADDR  0x081B6D2Cu    /* GetGlyphTilePointers font3 基址（原版 8x16 4bpp） */
#define POOL_TILE      0x212u         /* 专用 24 格：0x212..0x229 */
#define STATUS_LABEL_TILE 0x22Au      /* 状态标签专用 6 格：0x22A..0x22F */
#define STATUS_LABEL_PAL  0x0Du
#define NORMAL_FONT_ADDR  0x09000000u /* 中文 Normal 12px 字库 */
#define LV_FIRST_COL   4u
#define CLEAR_LAST_COL 8u             /* 清屏右界；性别实际位置 = 等级数字后空一格 */

/* 原版字形 nibble：0=透明 / 0xE=阴影 / 0xF=主墨。
 * 引擎把 0xF→调色板 idx1（主色）、0xE→idx8（阴影）、0→透明；
 * 具体颜色由「文本色号」选调色板银行决定（Lv=0x0D 白、♂=0x0B 蓝、♀=0x0C 红）。
 * 这里照同一映射做，才能和引擎画的字完全一致（早先全压成 idx1 令数字没阴影=“字体不对”）。 */
static uint8_t conv_nib(unsigned x)
{
    return (uint8_t)(x == 0xFu ? 1u : (x == 0xEu ? 8u : 0u));
}

/* digit: 0..9 → 字形 0xA1+n；0x10=♂(0xB5)、0x11=♀(0xB6)。palbank 为调色板银行号。 */
static void put_line_c_glyph(unsigned col, unsigned digit, unsigned palbank)
{
    uint8_t glyph;
    uint16_t tile;
    uint16_t maptile;
    const uint8_t *src;
    volatile uint16_t *dst;
    unsigned k;

    if (digit <= 9u) {
        glyph = (uint8_t)(0xA1u + digit);
        tile = (uint16_t)(POOL_TILE + 2u * digit);
    } else if (digit == 0x10u) {
        glyph = 0xB5u;
        tile = (uint16_t)(POOL_TILE + 20u);
    } else {
        glyph = 0xB6u;
        tile = (uint16_t)(POOL_TILE + 22u);
    }
    maptile = (uint16_t)(((uint16_t)(palbank & 0xFu) << 12) | tile);

    src = (const uint8_t *)(uintptr_t)(
        JP_FONT3_ADDR + ((uint32_t)(glyph & 0xF0u) << 6)
                      + ((uint32_t)(glyph & 0x0Fu) << 5));
    dst = (volatile uint16_t *)(uintptr_t)(VRAM_TILE_ADDR + (uint32_t)tile * 32u);
    /* ★ GBA VRAM 只接受 16/32 位写，8 位写会被忽略/别名化（实测成竖条）。
     *   每 2 字节合成 1 个 halfword 写；nibble 按引擎口径转换。 */
    for (k = 0u; k < 16u; ++k) {
        uint8_t a = src[2u * k], b = src[2u * k + 1u];
        uint16_t ra = (uint16_t)(conv_nib(a & 0x0Fu) | (uint16_t)(conv_nib((a >> 4) & 0x0Fu) << 4));
        uint16_t rb = (uint16_t)(conv_nib(b & 0x0Fu) | (uint16_t)(conv_nib((b >> 4) & 0x0Fu) << 4));
        dst[k] = (uint16_t)(ra | (uint16_t)(rb << 8));
    }
    for (k = 0u; k < 16u; ++k) {
        uint8_t a = src[0x200u + 2u * k], b = src[0x200u + 2u * k + 1u];
        uint16_t ra = (uint16_t)(conv_nib(a & 0x0Fu) | (uint16_t)(conv_nib((a >> 4) & 0x0Fu) << 4));
        uint16_t rb = (uint16_t)(conv_nib(b & 0x0Fu) | (uint16_t)(conv_nib((b >> 4) & 0x0Fu) << 4));
        dst[16u + k] = (uint16_t)(ra | (uint16_t)(rb << 8));
    }

    /* BG0 map 项：bit0-9=tile，bit10/11=翻转，bit12-15=调色板银行。
     * 调色板 D = 0xD000（**不是** 0x0D00；0x0D00 会设成 tile bit8+翻转位，
     * 指向垃圾 tile 0x312，实测屏上出现竖条）。
     * 数字用 D、♂ 用 B、♀ 用 C，由调用方的 palbank 决定。 */
    BG0_TEXT_MAP[16u * 32u + col] = maptile;
    BG0_TEXT_MAP[17u * 32u + col] = (uint16_t)(maptile | 1u);
}

/* 状态标签「状态」直写：2 个 12px 汉字，占 3 个 tile 列（第 2 字 phase=4
 * 与第 1 字共用中间列）。字模来自中文 Normal 字库，写进 0x22A..0x22F，
 * BG0 map row18/19 col1..3。这样不经过共享文本窗，不会覆盖标题/昵称的 tile。 */
/* 对战技能页的「威力/命中」框是 BG1 预渲染窗口，map base 0x06005800
 * （BG1CNT=0x4A01：视口在 block1，行距 32 个半字，顶左角 0x302E）；
 * 华丽大赛页（page 3）的「表演/干扰」框是 BG2 预渲染窗口，map 0x06006800
 * （BG2CNT=0x4C01：base 0x6000，视口在 block1 0x6800，顶左角 0x102E）。
 * 两页几何相同：rows13..19，左缘在 col1（x8）。
 *
 * 原图左缘在 col1（x8），BUG-28 把球移到 x0..16 后，球左半 x0..7 会露在
 * 框外。这里把 col1 的左边框复制到 col0、col1 改成原来的内区 col2，
 * 等于把框向左拉长 8px；幂等：只在 col1 还是对应页的顶左角时执行。
 *
 * ★ 调用点不在名字钩子：名字/左卡只在信息页重绘，切到技能页后钩子
 *   不再运行（GDB 写监视 0x06005B42 证实写入者是 page2 任务 0x0809DAC0
 *   的 DMA，LR=0x08077C3E）。所以从 SummaryTask_After（[S07] 派发器返回处）
 *   在任务跑完、map 已 DMA 好之后补一次。 */
#define MOVES_BOX_BATTLE_MAP  ((volatile uint16_t *)0x06005800u)
#define MOVES_BOX_CONTEST_MAP ((volatile uint16_t *)0x06006800u)

static volatile uint16_t *moves_box_map(uint8_t page)
{
    return (page == 3u) ? MOVES_BOX_CONTEST_MAP : MOVES_BOX_BATTLE_MAP;
}

static uint16_t moves_box_corner(uint8_t page)
{
    return (page == 3u) ? 0x102Eu : 0x302Eu;
}

static uint16_t moves_box_blank(uint8_t page)
{
    return (page == 3u) ? 0x1000u : 0x3000u;
}

/* 框已画好 = 详情已打开：对应 map 的 row13 col1 是顶左角。列表页该格是 0/blank。 */
static int moves_detail_open(uint8_t page)
{
    volatile uint16_t *map = moves_box_map(page);

    return map[13u * 32u + 1u] == moves_box_corner(page);
}

static void extend_moves_box(uint8_t page)
{
    volatile uint16_t *map = moves_box_map(page);
    uint16_t corner = moves_box_corner(page);
    unsigned row;

    if (map[13u * 32u + 1u] != corner)
        return;
    for (row = 13u; row <= 19u; ++row) {
        uint16_t edge = map[row * 32u + 1u];
        uint16_t inner = map[row * 32u + 2u];

        map[row * 32u + 0u] = edge;
        map[row * 32u + 1u] = inner;
    }
}

/* 详情页要清掉 BG0 直写的「状态」：BG0 优先级 0 高于 BG1 的 1，
 * 不清会压在威力/命中框上（实测底排残影）。0xF000 = tile0/pal F（透明），
 * 与框架里其它空白项一致。
 * ★ 只清我们自己写的 0x22A..0x22F 字模格：详情页的「命中」标签在
 *   row18 col3 也有一个字模（D1F3）；旧实现无条件清 cols1..3，会把
 *   它清成 F000，屏上「命」缺左半（GDB 写监视 0x0600F486 实证
 *   D1F3 后紧跟 SummaryTask_After 的 F000）。 */
static void clear_status_label(void)
{
    unsigned c;

    for (c = 0u; c < 3u; ++c) {
        uint16_t v;

        v = BG0_TEXT_MAP[18u * 32u + 1u + c];
        if ((v & 0xF000u) == (uint16_t)(STATUS_LABEL_PAL << 12)
            && (v & 0x03FFu) >= STATUS_LABEL_TILE
            && (v & 0x03FFu) <= STATUS_LABEL_TILE + 5u)
            BG0_TEXT_MAP[18u * 32u + 1u + c] = 0xF000u;

        v = BG0_TEXT_MAP[19u * 32u + 1u + c];
        if ((v & 0xF000u) == (uint16_t)(STATUS_LABEL_PAL << 12)
            && (v & 0x03FFu) >= STATUS_LABEL_TILE
            && (v & 0x03FFu) <= STATUS_LABEL_TILE + 5u)
            BG0_TEXT_MAP[19u * 32u + 1u + c] = 0xF000u;
    }
}

static void blit_two_glyphs(uint16_t gid0, uint16_t gid1, uint16_t tile_base)
{
    const uint16_t gid[2] = { gid0, gid1 };
    uint8_t buf[3][16][4];
    const uint8_t *font;
    volatile uint32_t *dst;
    const uint32_t *src;
    unsigned g, sx, sy, c, k;

    for (c = 0u; c < 3u; ++c)
        for (sy = 0u; sy < 16u; ++sy)
            for (k = 0u; k < 4u; ++k)
                buf[c][sy][k] = 0u;

    for (g = 0u; g < 2u; ++g) {
        font = (const uint8_t *)(uintptr_t)(NORMAL_FONT_ADDR
                                            + (uint32_t)gid[g] * 128u);
        for (sy = 0u; sy < 16u; ++sy) {
            for (sx = 0u; sx < 12u; ++sx) {
                unsigned tile = (sx >> 3) * 2u + (sy >> 3);
                unsigned off = tile * 32u + (sy & 7u) * 4u + ((sx & 7u) >> 1);
                uint8_t b = font[off];
                uint8_t n = (sx & 1u) ? (uint8_t)(b >> 4) : (uint8_t)(b & 0x0Fu);
                uint8_t v = (n == 0x0Fu) ? 1u : ((n == 0x0Eu) ? 8u : 0u);
                unsigned dx = g * 12u + sx;
                unsigned col = dx >> 3;
                unsigned bit = dx & 7u;
                unsigned bi = bit >> 1;
                uint8_t old = buf[col][sy][bi];

                if (bit & 1u)
                    old = (uint8_t)((old & 0x0Fu) | (uint8_t)(v << 4));
                else
                    old = (uint8_t)((old & 0xF0u) | v);
                buf[col][sy][bi] = old;
            }
        }
    }

    for (c = 0u; c < 3u; ++c) {
        dst = (volatile uint32_t *)(uintptr_t)(
            VRAM_TILE_ADDR + (uint32_t)(tile_base + 2u * c) * 32u);
        src = (const uint32_t *)(const void *)&buf[c][0][0];
        for (k = 0u; k < 8u; ++k)
            dst[k] = src[k];
        dst = (volatile uint32_t *)(uintptr_t)(
            VRAM_TILE_ADDR + (uint32_t)(tile_base + 2u * c + 1u) * 32u);
        src = (const uint32_t *)(const void *)&buf[c][8][0];
        for (k = 0u; k < 8u; ++k)
            dst[k] = src[k];
    }
}

/* 摘要页当前宝可梦结构地址（GRID_DIAG 实测 mon=0x02018010），
 * MON_DATA_STATUS=0x37。状态标签/状态框/图标统一查这里，不再依赖
 * 名字钩子的全局标志。 */
#define SUMMARY_CURRENT_MON ((void *)(uintptr_t)0x02018010u)

static int summary_current_has_status(void)
{
    return GET_MON_DATA(SUMMARY_CURRENT_MON, 0x37u) != 0u;
}

static void put_status_label(void)
{
    uint16_t maptile;
    unsigned c;

    if (!summary_current_has_status()) {
        clear_status_label();
        return;
    }
    blit_two_glyphs(0x0EE3u, 0x0AADu, STATUS_LABEL_TILE); /* 状, 态 */
    for (c = 0u; c < 3u; ++c) {
        maptile = (uint16_t)(((uint16_t)STATUS_LABEL_PAL << 12)
                             | (uint16_t)(STATUS_LABEL_TILE + 2u * c));
        BG0_TEXT_MAP[18u * 32u + 1u + c] = maptile;
        BG0_TEXT_MAP[19u * 32u + 1u + c] = (uint16_t)(maptile | 1u);
    }
}

void SummaryScreen_NameLayoutTiles_hook_C(const uint8_t *name, void *mon)
{
    unsigned lv, h = 0u, t = 0u, o, col;
    uint32_t g;

    (void)name;
    /* 先清掉 C 行 tx4..8 的旧表项，避免 Lv100→Lv5 残留。
     * 空白项用 0xF000（tile0/调色板F），与原版空白行实测值一致。
     * 蛋页通常不走本钩子（0x0809C3AA 的蛋分支直接跳过 0x0809D230），
     * 这里先清再判蛋，是给蛋/坏蛋留的兜底：原版蛋页只画球，不画 Lv/性别。 */
    for (col = LV_FIRST_COL; col <= CLEAR_LAST_COL; ++col) {
        BG0_TEXT_MAP[16u * 32u + col] = 0xF000u;
        BG0_TEXT_MAP[17u * 32u + col] = 0xF000u;
    }
    /* mon+0x13：bit0=坏蛋、bit2=蛋（正常怪为 0x02/0x00）。 */
    if ((((const uint8_t *)mon)[0x13] & 0x05u) != 0u)
        return;

    /* B 行：斜杠。种族名本体由 D230 在调用本钩子前已印好（left=2）。 */
    PRINT_NAME(s_slash_str, SLASH_COLOR, 1u, LINE_B_TOP);

    lv = GET_MON_DATA(mon, 0x38u) & 0xFFu;   /* +0x38 = level */
    if (lv > 100u)
        lv = 100u;
    /* 十进制拆位（减法，避免链入 __aeabi_uidiv/libgcc） */
    while (lv >= 100u) { lv -= 100u; h++; }
    while (lv >= 10u)  { lv -= 10u;  t++; }
    o = lv;

    col = LV_FIRST_COL;
    if (h)
        put_line_c_glyph(col++, h, 0x0Du);
    if (h || t)
        put_line_c_glyph(col++, t, 0x0Du);
    put_line_c_glyph(col++, o, 0x0Du);

    ++col;                                   /* 数字后空一格 */
    g = GET_GENDER(mon);                     /* 0=♂, 0xFE=♀, 其它=无性别 */
    if (g == 0u)
        put_line_c_glyph(col, 0x10u, 0x0Bu);
    else if (g == 0xFEu)
        put_line_c_glyph(col, 0x11u, 0x0Cu);

    /* 信息页/能力页等：put_status_label() 内部按当前 mon 状态决定画/清。
     * 对战技能页的清除/还原由 SummaryTask_After 在整页任务跑完后处理。 */
    put_status_label();
}

/* ─────────────────────────────────────────────────────────────────────
 * 紫色面板向下延长 3 格（0x0809C39C 入口跳板调用，见 hooks_origin.s [S06]；
 * 页面开场任务结束后再由 [S07] 补画一次，见 SummaryTask_After）
 *   BG3CNT map base = 28 → 0x0600E000，512x256 屏幕 ⇒ 两个 32 列屏块：
 *     块 0 @ 0x0600E000（map x0..255）
 *     块 1 @ 0x0600E800（map x256..511）
 *   左栏占 tx0..9，原布局：
 *     ty12..14 内区  001F | 0014×8 | 001C
 *     ty15     底边  080F | 081A×8 | 080C   ← 面板在此结束（y128）
 *     ty16..   棕色  0001…
 *   改成 ty15..17 内区、ty18 底边 ⇒ 面板延长到 y151，容纳 C 行和球。
 *
 * ★ 2026-12-05 蛋页实测：屏上显示的是**块 1**。两块原本都是原版短布局；
 *   旧实现只写块 0，所以普通怪页（显示块 0）正常延长，蛋页（显示块 1）
 *   仍是短框——即使块 0 的 map 里已是延长后的紫色行。用 DISPCNT 逐层关闭
 *   定位：关 BG3 时紫框消失；poke 块 0 的 ty15..17（棕/紫/换调色板）屏上
 *   纹丝不动，而块 1 的 ty15 正是屏上那条底边、ty16+ 是棕色。⇒ 必须两块
 *   都写。幂等：每次左栏重绘都会跑；只碰 tx0..9 的这几行，右栏/其它界面
 *   不受影响（块 1 在普通页不显示）。
 * ───────────────────────────────────────────────────────────────────── */
#define BG3_MAP_BLOCK0 ((volatile uint16_t *)0x0600E000u)
#define BG3_MAP_BLOCK1 ((volatile uint16_t *)0x0600E800u)

static void extend_bg3_block(volatile uint16_t *map)
{
    int tx;

    for (int ty = 15; ty <= 17; ty++) {
        map[ty * 32 + 0] = 0x001Fu;
        for (tx = 1; tx <= 8; tx++)
            map[ty * 32 + tx] = 0x0014u;
        map[ty * 32 + 9] = 0x001Cu;
    }

    /* BUG-44：卡片内区只到 row17；row18 留给下移后的状态小框，
     * 不再写卡片底边。状态框自己的上边框就是视觉收边。 */
}

void SummaryPanel_ExtendBg3(void)
{
    extend_bg3_block(BG3_MAP_BLOCK0);
    extend_bg3_block(BG3_MAP_BLOCK1);
}

/* ─────────────────────────────────────────────────────────────────────
 * BUG-44 详情页（page 2 且 BG1 威力/命中框已出现）：
 *   · 状态小框在 BG3 row18/19。详情页 BG1 框底排 row19 有透明像素，会
 *     透出 BG3 的状态框模板（0x08397614：0804×6/0017×3/080B），形成
 *     白/紫残影，所以详情页把 row19 刷成棕色 0x0001。关掉详情后，
 *     有状态框的怪（row18 首格 = 0x0004）恢复模板，紫色卡片底边才和
 *     进详情前一致；无状态框的怪（row18 = 0x0001）保持棕色。
 *   · BG0 直写的「状态」优先级 0，会压在 BG1 框上，详情页清掉；列表页
 *     每帧重画（幂等）。
 *   · 状态图标是 OAM。不能认 0x02021DA0 那个字节（runtime 读到 0，
 *     对应的 gSprites[0] 是右栏图标）。可靠做法：在 gSprites 里找
 *     template == 0x083975C8 的那一个（扫描实测唯一，struct 0x02020224，
 *     id=8），置 +0x3E bit2 invisible；离开详情清掉。
 * ───────────────────────────────────────────────────────────────────── */
#define STATUS_BOX_COLS      10u
#define GSPRITES_BASE        0x02020004u
#define SPRITE_STRIDE        0x44u
#define SPRITE_COUNT         65u
#define STATUS_ICON_TEMPLATE 0x083975C8u

static void hide_bg3_status_row19(void)
{
    unsigned c;

    for (c = 0u; c < STATUS_BOX_COLS; ++c)
        BG3_MAP_BLOCK0[19u * 32u + c] = 0x0001u;
}

/* 关掉详情回到列表页：有状态小框的怪要把 row19 恢复成模板第二排
 * （0x08397614：0804×6 / 0017×3 / 080B），否则紫色卡片底边变棕。
 * 没状态小框的怪（row18 不是模板首格 0x0004）保持棕色，避免凭空
 * 多出半个白胶囊。 */
static void restore_bg3_status_row19(void)
{
    const uint16_t *src = (const uint16_t *)(uintptr_t)0x08397614u;
    int has_box = BG3_MAP_BLOCK0[18u * 32u] == 0x0004u;
    unsigned c;

    for (c = 0u; c < STATUS_BOX_COLS; ++c)
        BG3_MAP_BLOCK0[19u * 32u + c] = has_box ? src[c] : 0x0001u;
}

static void set_status_icon_visible(int visible)
{
    unsigned i;

    for (i = 0u; i < SPRITE_COUNT; ++i) {
        uintptr_t base = GSPRITES_BASE + (uint32_t)i * SPRITE_STRIDE;
        volatile uint16_t *flags;

        if (*(volatile uint32_t *)(base + 0x14u) != STATUS_ICON_TEMPLATE)
            continue;
        flags = (volatile uint16_t *)(base + 0x3Eu);
        if (visible)
            *flags = (uint16_t)(*flags & (uint16_t)~4u);
        else
            *flags = (uint16_t)(*flags | 4u);
        return;
    }
}

/* 详情页关掉后，游戏只擦不重画 C 行 col3 的「Lv」小字（GDB 写监视
 * 0x0600F046：Erase 0x0806F1A0 从 0x0809D5E2 写入 F000，之后没有回画）。
 * 0x0809C348(glyph,left,top) 是游戏自己的直接 tilemap 写法
 * （0x0809C310 写 0x0600F000 + top*64 + left*2，tile = F000|0x200|glyph*2），
 * 卡片重画时就是 0x0809C478 用 (3,3,0x10) 调它。这里原样补回。
 * 只在 C 行确有数字（col4 仍指向 D 调色板的 0x212..0x229 字模）时补，
 * 蛋页 C 行被清空 → 不会凭空多出 Lv。 */
static void restore_lv_label_if_needed(void)
{
    uint16_t v = BG0_TEXT_MAP[16u * 32u + 4u];
    uint16_t lab = BG0_TEXT_MAP[17u * 32u + 3u];

    if ((v & 0xF000u) != 0xD000u)
        return;
    if ((v & 0x03FFu) < POOL_TILE || (v & 0x03FFu) > (POOL_TILE + 23u))
        return;
    /* 「威力/命中」标签的保留字模占着 row17 col3 这个共享格时，
     * 不能再画 Lv 小字：Lv 的上班格正好也是这一格，会把「命」的
     * 左上 tile 覆盖成 F207（实测「命」缺左半）。 */
    if ((lab & 0xF000u) == 0xD000u
        && (lab & 0x03FFu) >= 0x1F0u && (lab & 0x03FFu) <= 0x1F9u)
        return;
    ((void (*)(uint32_t, uint32_t, uint32_t))(0x0809C348u | 1u))(3u, 3u, 0x10u);
}

/* 详情关掉后，对应 map 的 col1.. 会被游戏清回列表页状态，但我们插进去的
 * col0 不归它管，会留下一条 8px 边框（还挡住精灵球左半）。列表页的 col0
 * 原值：对战 BG1 = 0x3000，华丽大赛 BG2 = 0x1000。 */
static void restore_moves_box_col0(uint8_t page)
{
    volatile uint16_t *map = moves_box_map(page);
    uint16_t blank = moves_box_blank(page);
    unsigned row;

    for (row = 13u; row <= 19u; ++row)
        map[row * 32u + 0u] = blank;
}

/* 页面绘制完成后补框/清标签（仅对战技能页 page 2；华丽大赛页 page 3
 * 仍在排查，暂不在这里处理）。
 * 由 S07 在任务派发器 0x08077C3E 返回后调用：摘要任务自己的槽位会移动
 * （列表页 0x03004AA0 / 详情页 0x03004A78），所以只认 record+0 的函数指针。 */
void SummaryPage_After(uint32_t fn)
{
    uint8_t page = *(volatile uint8_t *)(uintptr_t)0x0201800Bu;

    if (page == 3u) {
        /* 华丽大赛页：列表任务 0x0809DCC0 返回列表时要恢复状态框/标签/
         * 图标（0x0809DE6C 的 S07 时序问题不在这里处理）；详情任务
         * 0x0809DAC0 保持隐藏。S07 时 moves_detail_open(3u) 不可靠，
         * 所以用任务函数区分，而不是 BG2 map。 */
        if (fn == 0x0809DCC0u) {
            if (summary_current_has_status()) {
                restore_bg3_status_row19();
                put_status_label();
                set_status_icon_visible(1);
            } else {
                clear_status_label();
                hide_bg3_status_row19();
                set_status_icon_visible(0);
            }
        } else {
            clear_status_label();
            hide_bg3_status_row19();
            set_status_icon_visible(0);
        }
    } else if (page == 2u) {
        /* 对战技能页（BG1 0x5800 / 0x302E）。 */
        if (moves_detail_open(2u)) {
            extend_moves_box(2u);
            clear_status_label();
            hide_bg3_status_row19();
            set_status_icon_visible(0);
        } else {
            restore_moves_box_col0(2u);
            if (summary_current_has_status()) {
                restore_bg3_status_row19();
                put_status_label();
                set_status_icon_visible(1);
            } else {
                clear_status_label();
                hide_bg3_status_row19();
                set_status_icon_visible(0);
            }
        }
    } else {
        if (summary_current_has_status()) {
            restore_bg3_status_row19();
            set_status_icon_visible(1);
        } else {
            clear_status_label();
            hide_bg3_status_row19();
            set_status_icon_visible(0);
        }
    }
    restore_lv_label_if_needed();
}

void SummaryTask_After(uint32_t record)
{
    uint32_t fn;

    /* 0x0809D7E4 = 信息页任务；0x0809DAC0 = 对战/华丽大赛详情页；
     * 0x0809DCC0 = 华丽大赛列表页任务（只做 SummaryPage_After 的
     * 状态清理，不做面板扩展）。任务槽不是固定的：列表页在
     * 0x03004AA0、详情页在 0x03004A78；只认函数指针，不认槽位。 */
    fn = *(volatile uint32_t *)record & ~1u;
    if (fn != 0x0809D7E4u && fn != 0x0809DAC0u && fn != 0x0809DCC0u)
        return;
    if (fn != 0x0809DCC0u)
        SummaryPanel_ExtendBg3();
    SummaryPage_After(fn);
}
