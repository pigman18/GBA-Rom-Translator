/*
 * DrawMonDescriptorStatus_hook.c — 队伍列表状态描述符中文化（BUG-36/37）
 *
 * ═══ 问题本质 ═══
 * 学习列表右侧的 `おぼえられる！` / `おぼえられない` / `おぼえている` 不是
 * PrintNextChar 的文本串，而是 DrawMonDescriptorStatus（日版 0x08068EB8）
 * 从预渲染描述符表里取 7×2 个 tile 号直接写 BG0 map：
 *   - 美版：tools/pokeruby/src/party_menu.c:1129
 *   - TM/HM 调用：tools/pokeruby/src/pokemon_menu.c:933 sub_808AE8C
 *       egg 或 !CanMonLearnTMHM → 0x9A
 *       pokemon_has_move       → 0xA8
 *       其它                    → 0x8C
 *   - 日版描述符表 0x083506F6，14B/组；组 10=0x8C / 组 11=0x9A / 组 12=0xA8
 *
 * ═══ 本 hook 的边界 ═══
 * - 只接 0x00 / 0x8C / 0x9A / 0xA8 四个 offset；其它 offset 由 entry.s 重放原函数。
 *   0x00 = 进化石/道具用的「つかえません」描述符（BUG-37）。
 * - 用现有 Small 中文字库（ADDR_FONT_CHS_SMALL）画 4 个 8px 字；
 *   不生成新字模、不改文本引擎、不覆盖原描述符共享 tile。
 * - 文本/指针来自 patches/bug36_learn_status.asm：
 *     0x087FFF00 起 4 个标签指针 + 4×4 个 F7 00 hi lo token。
 *
 * ═══ 绘制几何（实测）═══
 * - 原状态块：BG0 charBase=1（0x06004000），map 0x0600F000；
 *   7 列 × 2 行；原字色 nibble 1=白 / 2=灰。
 * - tile 区：0x1A0..0x1BD（30 个 tile，3 个 tile 块；4 个标签，offset 0 复用块 0）。学习列表/雷之石帧实测：
 *     BG0 map 引用 0 次、30 个 tile 内容全 0；
 *     避开 Lv/性别 0x14C..0x151、状态图标 0x18C..0x19B、
 *     底部提示 0x159..0x160、文本 arena 0xD7..0x14B。
 * - 每标签 4 字 × 10px = 40px，占 5 列 × 2 行 = 10 tile；
 *   居中于 7 列块：相对列 1..5（像素 x=8..47）。
 *   4 个标签：0x8C/0x9A/0xA8 + BUG-37 的 0x00（不能使用）。
 *   offset 0 复用 tile 块 0（0x1A0..0x1A9）：雷之石队伍列表只出现
 *   offset 0，学习列表只出现 0x8C/0x9A/0xA8，两者不同屏，可安全复用。
 * - Small 字库墨迹 x0..9 / y6..15；15→调色板 1（白）、14→2（灰）。
 */
#include <stdint.h>
#include "game.h"
#include "text_grid.h"

#define BUG36_DESC_MAP_PTRS \
    ((const uint32_t *)(uintptr_t)ADDR_DESC_MAP_PTRS)
#define BUG36_LABEL_PTRS \
    ((const uint8_t * const *)(uintptr_t)ADDR_BUG36_LABEL_PTRS)

#define BUG36_BG0CNT        (*(volatile uint16_t *)0x04000008u)
#define BUG36_BG_CHAR_BASE  0x06004000u   /* BG0CNT charBase==1 */
#define BUG36_TILE_BASE     0x1A0u
#define BUG36_TILE_STRIDE   10u           /* 5 列 × 2 行 */
#define BUG36_LABEL_COLS    5u
#define BUG36_LABEL_CHARS   4u
#define BUG36_PITCH_PX      10u
#define BUG36_LABEL_X0      8u            /* 7 列块内居中：1 列空白 + 5 列标签 */
#define BUG36_BLOCK_COLS    7u
#define BUG36_INK_W         10u           /* 含 x9 阴影 */
#define BUG36_INK_TOP       6u
#define BUG36_INK_H         10u

static uint8_t dmd_glyph_px(const uint8_t *g, unsigned x, unsigned y)
{
    unsigned tile = (x >> 3) * 2u + (y >> 3);
    unsigned off = tile * 32u + (y & 7u) * 4u + ((x & 7u) >> 1);
    uint8_t b = g[off];
    return (x & 1u) ? (uint8_t)(b >> 4) : (uint8_t)(b & 0x0Fu);
}

static void dmd_pair_set(uint8_t *buf, unsigned x, unsigned y, uint8_t v)
{
    uint8_t *p = buf + (y >> 3) * 32u + (y & 7u) * 4u + (x >> 1);
    if (x & 1u)
        *p = (uint8_t)((*p & 0x0Fu) | (uint8_t)(v << 4));
    else
        *p = (uint8_t)((*p & 0xF0u) | (uint8_t)(v & 0x0Fu));
}

static uint8_t dmd_status_color(uint8_t v)
{
    /* 原状态字色实测：bank0 nibble 1=白 0x7FFF / 2=灰 0x35AD；
     * Small 官方 bin 每像素 15=主墨 / 14=阴影。 */
    if (v == 15u)
        return 1u;
    if (v == 14u)
        return 2u;
    return 0u;
}

static int dmd_prepare_glyphs(const uint8_t *tokens,
                                const uint8_t *glyphs[BUG36_LABEL_CHARS])
{
    uint32_t i;

    for (i = 0u; i < BUG36_LABEL_CHARS; ++i)
    {
        const uint8_t *t = tokens + i * 4u;
        uint32_t hi, lo, gidx;

        if (t[0] != 0xF7u || t[1] != 0x00u)
            return 0;
        hi = t[2];
        lo = t[3];
        gidx = (uint32_t)GRID_LEAD_ADJUST(hi) * 256u + lo;
        if (gidx >= GRID_GLYPH_SLOTS)
            return 0;
        glyphs[i] = (const uint8_t *)(uintptr_t)
            (ADDR_FONT_CHS_SMALL + gidx * GRID_GLYPH_BYTES);
    }
    return 1;
}

/* ── normal 字号实验（统一渲染器参数：font/pitch/ink/tile_base）──
 * 4 字 × 12px = 48px，7 列（x=4..51），tile 基址 0x1A0，共 14 tile。
 * offset 0 只在进化石队伍列表出现，与学习列表不同屏，可复用块 0。 */
#define DMD_NORMAL_COLS     5u
#define DMD_NORMAL_X0       4u
#define DMD_NORMAL_PITCH    10u
#define DMD_NORMAL_INK_W    10u
#define DMD_NORMAL_INK_TOP  6u
#define DMD_NORMAL_INK_H    10u

static void dmd_draw_normal(volatile uint16_t *map, uint32_t tile_base,
                            const uint8_t *tokens)
{
    uint32_t j, y, x;

    for (j = 0u; j < DMD_NORMAL_COLS; ++j)
    {
        uint8_t colbuf[64];
        volatile uint32_t *dst = (volatile uint32_t *)(uintptr_t)
            (BUG36_BG_CHAR_BASE + (tile_base + j) * 32u);
        volatile uint32_t *dbt = (volatile uint32_t *)(uintptr_t)
            (BUG36_BG_CHAR_BASE + (tile_base + j + 0x10u) * 32u);

        for (y = 0u; y < 64u; ++y)
            colbuf[y] = 0u;

        for (y = DMD_NORMAL_INK_TOP; y < DMD_NORMAL_INK_TOP + DMD_NORMAL_INK_H; ++y)
        {
            for (x = 0u; x < 8u; ++x)
            {
                uint32_t sx = j * 8u + x;
                uint32_t i, gx;
                const uint8_t *g;
                uint8_t v;

                i = 0u;
                gx = sx;
                while (gx >= DMD_NORMAL_PITCH)
                {
                    gx -= DMD_NORMAL_PITCH;
                    i++;
                }
                if (i >= BUG36_LABEL_CHARS || gx >= DMD_NORMAL_INK_W)
                    continue;
                {
                    const uint8_t *t = tokens + i * 4u;
                    uint32_t gidx = (uint32_t)GRID_LEAD_ADJUST(t[2]) * 256u + t[3];
                    if (gidx >= GRID_GLYPH_SLOTS)
                        continue;
                    g = (const uint8_t *)(uintptr_t)
                        (ADDR_FONT_CHS_SMALL + gidx * GRID_GLYPH_BYTES);
                }
                v = dmd_glyph_px(g, gx, y);
                /* 原版状态字实测是单色白（nibble 1），无灰色阴影；
                 * Small 字库的 14=阴影只剩会糊成灰描边（BUG-36 复查）。 */
                if (v == 15u)
                    dmd_pair_set(colbuf, x, y, 1u);
            }
        }

        {
            const uint32_t *src = (const uint32_t *)(const void *)colbuf;
            for (y = 0u; y < 8u; ++y)
                dst[y] = src[y];
            for (y = 0u; y < 8u; ++y)
                dbt[y] = src[8u + y];
        }

        map[j + 1u] = (uint16_t)(tile_base + j);
        map[j + 1u + 0x20u] = (uint16_t)(tile_base + j + 0x10u);
    }
    map[0] = 0u;
    map[6] = 0u;
    map[0x20u] = 0u;
    map[0x26u] = 0u;
}

static void dmd_draw_label(volatile uint16_t *map, uint32_t tile_base,
                             const uint8_t *glyphs[BUG36_LABEL_CHARS])
{
    uint32_t j, y, x, c;

    for (j = 0u; j < BUG36_LABEL_COLS; ++j)
    {
        uint32_t top = tile_base + j * 2u;
        uint32_t colbuf[16];
        uint8_t *bytes = (uint8_t *)(void *)colbuf;

        for (x = 0u; x < 16u; ++x)
            colbuf[x] = 0u;

        for (y = BUG36_INK_TOP; y < BUG36_INK_TOP + BUG36_INK_H; ++y)
        {
            for (x = 0u; x < 8u; ++x)
            {
                uint32_t px = BUG36_LABEL_X0 + j * 8u + x;

                for (c = 0u; c < BUG36_LABEL_CHARS; ++c)
                {
                    uint32_t start = BUG36_LABEL_X0 + c * BUG36_PITCH_PX;

                    if (px >= start && px < start + BUG36_INK_W)
                    {
                        uint8_t v = dmd_status_color(
                            dmd_glyph_px(glyphs[c], px - start, y));

                        if (v != 0u)
                            dmd_pair_set(bytes, x, y, v);
                        break;
                    }
                }
            }
        }

        {
            volatile uint32_t *dst = (volatile uint32_t *)(uintptr_t)
                (BUG36_BG_CHAR_BASE + top * 32u);
            for (x = 0u; x < 16u; ++x)
                dst[x] = colbuf[x];
        }

        map[j + 1u] = (uint16_t)top;
        map[j + 1u + 0x20u] = (uint16_t)(top + 1u);
    }

    map[0] = 0u;
    map[6] = 0u;
    map[0x20] = 0u;
    map[0x26] = 0u;
}

uint32_t DrawMonDescriptorStatus_C(uint32_t monIndex, uint32_t descriptorOffset,
                             uint32_t isDouble)
{
    uint32_t label_idx;
    uint32_t tile_idx;
    uint32_t map_addr;
    uint16_t bg0cnt;
    const uint8_t *tokens;
    const uint8_t *glyphs[BUG36_LABEL_CHARS];

    if (descriptorOffset == 0x8Cu)
    {
        label_idx = 0u;
        tile_idx = 0u;
    }
    else if (descriptorOffset == 0x9Au)
    {
        label_idx = 1u;
        tile_idx = 1u;
    }
    else if (descriptorOffset == 0xA8u)
    {
        label_idx = 2u;
        tile_idx = 2u;
    }
    else if (descriptorOffset == 0x00u)
    {
        label_idx = 3u;
        tile_idx = 0u;      /* 复用块 0：offset 0 与 0x8C/0x9A/0xA8 不同屏 */
    }
    else
        return 0u;

    if (monIndex > 5u)
        return 0u;

    map_addr = BUG36_DESC_MAP_PTRS[monIndex + (isDouble != 0u ? 6u : 0u)];
    if (map_addr < 0x0600F000u || map_addr >= 0x0600F800u)
        return 0u;

    bg0cnt = BUG36_BG0CNT;
    if (((bg0cnt >> 2) & 3u) != 1u)
        return 0u;

    tokens = BUG36_LABEL_PTRS[label_idx];
    if ((uintptr_t)tokens < 0x08000000u || (uintptr_t)tokens >= 0x08800000u)
        return 0u;
    if (!dmd_prepare_glyphs(tokens, glyphs))
        return 0u;

    dmd_draw_normal((volatile uint16_t *)(uintptr_t)map_addr,
                    BUG36_TILE_BASE + tile_idx * BUG36_TILE_STRIDE,
                    tokens);
    return 1u;
}
