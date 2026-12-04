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

    map[18 * 32 + 0] = 0x080Fu;
    for (tx = 1; tx <= 8; tx++)
        map[18 * 32 + tx] = 0x081Au;
    map[18 * 32 + 9] = 0x080Cu;
}

void SummaryPanel_ExtendBg3(void)
{
    extend_bg3_block(BG3_MAP_BLOCK0);
    extend_bg3_block(BG3_MAP_BLOCK1);
}

/* 页面开场任务 0x0809D7E4（page=1）会把 BG3 ty17..20 刷成棕色 0x0001，
 * 覆盖刚延长的面板。任务派发器 0x08077C20 在 0x08077C3E 返回到任务调用之后，
 * [S07] 的跳板在那里调用本函数；record=0x03004A78 即信息页任务记录
 * （派发表 0x03004A50 + 1*40；任务函数内部状态 r6=record+8=0x03004A80，
 * runtime 实测 r3=r6+4=0x03004A84）。
 *
 * ★ 只认槽位地址不够：0x03004A78 是通用任务槽，开机时地图任务也在这里
 *   （实测 record+0 = 0x08066789），旧版 S07 会把紫块写进地图的 BG3 map，
 *   启动首帧就出现品红/浅蓝块。必须同时核对 record+0 的**任务函数指针**
 *   是否为页面开场任务 0x0809D7E5（Task_New 在 0x0809DA76..DA7A 装入，
 *   带 Thumb 位）。这是任务身份，不是坐标/窗口字段猜测。 */
void SummaryTask_After(uint32_t record)
{
    if (record != 0x03004A78u)
        return;
    if ((*(volatile uint32_t *)record & ~1u) != 0x0809D7E4u)
        return;
    SummaryPanel_ExtendBg3();
}
