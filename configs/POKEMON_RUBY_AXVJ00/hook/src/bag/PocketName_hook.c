/*
 * PocketName_hook.c — 背包口袋名（BG 固定文字）中文化
 *
 * ═══ 为什么不能走 tiles_patcher ═══
 * 口袋名不是 sprite，也不是一张可整体替换的 tileset 图：
 *   - 静态绘制 0x0809FEB0(map, pocket)：读字节表 0x08397A94 的 8 字节，
 *     直接写 BG2 map x=4..11 / y=10..11（下排 tile = 上排 +0x10）。
 *   - 滑动绘制 0x0809FEF0(map, count, half, dir)：按 (count-dir)*8+half*dir
 *     读同一张表的连续 8 字节，跨行混合两个口袋名。
 * 表里的 tile 号与 BG1/BG2 其它 UI 共用 char（0x06004000），
 * 直接替换 tileset tile 会连累其它引用（18 帧 dump 里 0x21..0x43 多处共用）。
 * 因此本 hook 只接管这两个绘制函数：运行时用 normal 字库把文本画到
 * 专用 tile 区（默认 0x45..0x4C 上排 / 0x55..0x5C 下排），再写 map。
 * 文本与字号来自 patches/bag_pocket_names.asm。
 *
 * ═══ 参数（patch 注入）═══
 *   ADDR_POCKET_LABEL_PTRS: 5 × u32，指向每个口袋名的 F7 token 串
 *   ADDR_POCKET_PARAMS:     u8 pitch, ink_top, ink_h, tile_base, 4B 保留
 *
 * ═══ 字库格式（text_grid.h）═══
 *   NORMAL 0x09000000，7168 槽 × 128B，顺序 TL/BL/TR/BR，
 *   4bpp 低半字节=左像素；墨迹 12×12 在 16×16 槽的 x=0..11 / y=3..14。
 *   F7 00 hi lo → 槽号 = GRID_LEAD_ADJUST(hi)*256 + lo。
 *
 * ═══ 颜色（背包 BG2 运行时调色板 bank0，实测）═══
 *   6 = 条带上下边框（深蓝灰）、10 = 条带黄背景、
 *   15 = 文字主墨（黑）、14 = 文字阴影（暗黄）。
 *   字库墨迹值 15/14 直接作为 tile 像素索引。
 */
#include <stdint.h>
#include "game.h"
#include "text_grid.h"

#define PN_LABEL_PTRS \
    ((const uint8_t * const *)(uintptr_t)ADDR_POCKET_LABEL_PTRS)
#define PN_PARAMS \
    ((const uint8_t *)(uintptr_t)ADDR_POCKET_PARAMS)

#define PN_BG2CNT           (*(volatile uint16_t *)0x0400000Cu)
#define PN_BG_CHAR_BASE     0x06004000u   /* BG2CNT charBase==1 */
#define PN_COLS             8u
#define PN_W                64u
#define PN_H                16u
#define PN_MAP_TOP_OFF      0x288u        /* 字节偏移；map x=4..11 / y=10 */
#define PN_MAP_BOT_OFF      0x2C8u        /* map x=4..11 / y=11 */
#define PN_MAX_CHARS        6u
/* 游戏自己的 sCurrentBagPocket（0-based）；Bag_RedrawPocket_entry.s 同源。
 * 不再用自定义 EWRAM 保存位：继续游戏读档会写 EWRAM 末尾，曾导致黑屏。 */
#define PN_BAG_POCKET       (*(volatile uint8_t *)0x02038258u)

#define PN_C_BORDER         6u
#define PN_C_BG             10u
#define PN_C_INK            15u
#define PN_C_SHADOW         14u

static uint8_t pn_param(unsigned i)
{
    return PN_PARAMS[i];
}

static uint8_t pn_glyph_px(const uint8_t *g, unsigned x, unsigned y)
{
    unsigned tile = (x >> 3) * 2u + (y >> 3);
    unsigned off = tile * 32u + (y & 7u) * 4u + ((x & 7u) >> 1);
    uint8_t b = g[off];
    return (x & 1u) ? (uint8_t)(b >> 4) : (uint8_t)(b & 0x0Fu);
}

static int pn_name_len(const uint8_t *tokens)
{
    int n = 0;
    if ((uintptr_t)tokens < 0x08000000u || (uintptr_t)tokens >= 0x08800000u)
        return 0;
    while (n < (int)PN_MAX_CHARS)
    {
        const uint8_t *t = tokens + n * 4;
        if (t[0] != 0xF7u || t[1] != 0x00u)
            break;
        n++;
    }
    return n;
}

static const uint8_t *pn_glyph(const uint8_t *tokens, int i)
{
    const uint8_t *t = tokens + i * 4;
    uint32_t gidx = (uint32_t)GRID_LEAD_ADJUST(t[2]) * 256u + t[3];
    if (gidx >= GRID_GLYPH_SLOTS)
        return 0;
    return (const uint8_t *)(uintptr_t)
        (ADDR_FONT_CHS_NORMAL + gidx * GRID_GLYPH_BYTES);
}

/* 渲染名字行 row 的第 ncol 列（8×16 像素）。row 0 = 表行 0（空白）。 */
static void pn_render_col(int row, int ncol, uint8_t out[PN_H][8])
{
    const uint8_t *tokens;
    unsigned pitch, ink_top, ink_h;
    int n, i, x, y, x0;
    unsigned text_w;

    for (y = 0; y < (int)PN_H; ++y)
        for (x = 0; x < 8; ++x)
            out[y][x] = (y == 0 || y == (int)PN_H - 1) ? PN_C_BORDER : PN_C_BG;

    if (row <= 0 || row > 5)
        return;
    tokens = PN_LABEL_PTRS[row - 1];
    n = pn_name_len(tokens);
    if (n == 0)
        return;

    pitch = pn_param(0);
    ink_top = pn_param(1);
    ink_h = pn_param(2);
    if (pitch < 8u || pitch > 16u) pitch = 12u;
    if (ink_top > 8u) ink_top = 3u;
    if (ink_h < 8u || ink_h > 16u) ink_h = 12u;

    text_w = (unsigned)n * pitch;
    x0 = text_w >= PN_W ? 0 : (int)((PN_W - text_w) >> 1);

    for (y = 0; y < (int)PN_H; ++y)
    {
        if ((unsigned)y < ink_top || (unsigned)y >= ink_top + ink_h)
            continue;
        for (x = 0; x < 8; ++x)
        {
            int sx = ncol * 8 + x;
            int rel = sx - x0;
            unsigned mx;
            uint8_t v;
            const uint8_t *g;

            if (rel < 0)
                continue;
            i = 0;
            while (i < n && (unsigned)rel >= (unsigned)(i + 1) * pitch)
                i++;
            if (i >= n)
                continue;
            mx = (unsigned)rel - (unsigned)i * pitch;
            if (mx >= GRID_INK_W)
                continue;
            g = pn_glyph(tokens, i);
            if (g == 0)
                continue;
            v = pn_glyph_px(g, mx, (unsigned)y);
            if (v == PN_C_INK || v == PN_C_SHADOW)
                out[y][x] = v;
        }
    }
}

static void pn_write_col(const uint8_t out[PN_H][8],
                         volatile uint8_t *char_base, unsigned tile_top)
{
    unsigned y, x;
    volatile uint8_t *top = char_base + tile_top * 32u;
    volatile uint8_t *bot = char_base + (tile_top + 0x10u) * 32u;

    for (y = 0; y < 8u; ++y)
    {
        for (x = 0; x < 8u; ++x)
        {
            uint8_t vt = out[y][x];
            uint8_t vb = out[y + 8u][x];
            volatile uint8_t *pt = top + y * 4u + (x >> 1);
            volatile uint8_t *pb = bot + y * 4u + (x >> 1);
            if (x & 1u)
            {
                *pt = (uint8_t)((*pt & 0x0Fu) | (uint8_t)(vt << 4));
                *pb = (uint8_t)((*pb & 0x0Fu) | (uint8_t)(vb << 4));
            }
            else
            {
                *pt = (uint8_t)((*pt & 0xF0u) | (uint8_t)(vt & 0x0Fu));
                *pb = (uint8_t)((*pb & 0xF0u) | (uint8_t)(vb & 0x0Fu));
            }
        }
    }
}

static int pn_prepare(uint32_t map, unsigned *tile_base,
                      volatile uint8_t **char_base)
{
    uint16_t cnt = PN_BG2CNT;
    unsigned tb;

    if (map < 0x02000000u || map >= 0x02040000u)
        return 0;
    if (((cnt >> 2) & 3u) != 1u)          /* charBase 必须是 1 → 0x06004000 */
        return 0;
    tb = pn_param(3);
    if (tb < 0x40u || tb > 0x70u)
        tb = 0x45u;
    *tile_base = tb;
    *char_base = (volatile uint8_t *)PN_BG_CHAR_BASE;
    return 1;
}

static void pn_write_map(volatile uint16_t *m, unsigned tile_base, unsigned col)
{
    m[(PN_MAP_TOP_OFF >> 1) + col] = (uint16_t)tile_base;
    m[(PN_MAP_BOT_OFF >> 1) + col] = (uint16_t)(tile_base + 0x10u);
}

/* 静态：显示第 pocket 个口袋名（1..5），整条 8 列都写。 */
uint32_t PocketName_DrawStatic_C(uint32_t map, uint32_t pocket)
{
    uint8_t out[PN_H][8];
    volatile uint8_t *char_base;
    unsigned tile_base, col;
    volatile uint16_t *m;

    pocket &= 0x1Fu;
    if (pocket < 1u || pocket > 5u)
        return 0;
    if (!pn_prepare(map, &tile_base, &char_base))
        return 0;

    m = (volatile uint16_t *)(uintptr_t)map;
    for (col = 0; col < PN_COLS; ++col)
    {
        pn_render_col((int)pocket, (int)col, out);
        pn_write_col(out, char_base, tile_base + col);
        pn_write_map(m, tile_base + col, col);
    }
    return 1u;
}

/* 滑动：复刻原函数 (count-dir)*8 + half*dir 的跨行取列逻辑。 */
uint32_t PocketName_DrawSlide_C(uint32_t map, uint32_t count,
                                uint32_t half, uint32_t dir)
{
    uint8_t out[PN_H][8];
    int d = (int)(int8_t)(dir & 0xFFu);
    int base, col;
    unsigned tile_base;
    volatile uint8_t *char_base;
    volatile uint16_t *m;

    if (d != -1 && d != 1)
        return 0;
    count &= 0xFFu;
    half &= 0xFFu;
    if (count == 1u && d == 1)
        count = 6u;
    if (count == 6u && d == -1)
        count = 1u;
    base = (((int)count - d) << 3) + (int)half * d;
    if (base < 0)
        return 0;
    if (!pn_prepare(map, &tile_base, &char_base))
        return 0;

    m = (volatile uint16_t *)(uintptr_t)map;
    for (col = 0; col < (int)PN_COLS; ++col)
    {
        int idx = base + col;
        int name = idx >> 3;
        int ncol = idx & 7;
        if (name < 0 || name > 5)
        {
            name = 0;
            ncol = 0;
        }
        pn_render_col(name, ncol, out);
        pn_write_col(out, char_base, tile_base + (unsigned)col);
        pn_write_map(m, tile_base + (unsigned)col, (unsigned)col);
    }
    return 1u;
}

/* 背包初始化会 DMA 清空 0x06004000+0x14000（GDB watch 实证），把前面
 * 静态 hook 写的 tile 覆盖。0x08051CDC（状态机 case 0 收尾）调用本函数
 * 重绘一次；pocket 从 EWRAM 保存值读。 */
uint32_t PocketName_Redraw_C(void)
{
    uint32_t p = (uint32_t)PN_BAG_POCKET;
    if (p > 4u)
        return 0;
    return PocketName_DrawStatic_C(0x020221CCu, p + 1u);
}
