/* =====================================================================================
 * text_draw.c — 4bpp 合成、tile 落址、绘制入口
 *
 * 从 PrintNextChar_hook.c 原样搬出，零行为变化：
 *   §1 基础常量
 *   §2 目标格：一次打印的落址参数
 *   §3 4bpp 读写原语（GBA VRAM 禁止 byte 写，一律 32bit）
 *   §4 tile 落址
 *   §5 颜色与字库
 *   §6 流宽度（导出给 MapNamePopup 等复用）
 *   §7 一行 8px 像素列的读取（按 mode 拆成 4 个落址原语）
 *   §9 发射：把 p0/p1 写入 VRAM/缓冲（按 mode 拆成 4 个落址原语）
 *   §10 两个绘制核心（合成像素）+ 空格/跳过原语
 *   §11 每个 textMode 的入口（主文件 sPrintGlyphFuncs[textMode] 指向）
 * ===================================================================================== */
#include "game.h"
#include "text_grid.h"
#include "text_tile.h"
#include "text_control.h"
#include "text_draw.h"

/* =====================================================================
 * §1 基础常量
 * ===================================================================== */
#define TPL_TILE_DATA    0x0C
#define TPL_TILEMAP      0x10

/* =====================================================================
 * §2 目标格：一次打印的落址参数
 * ===================================================================== */
static int grid_is_buffered(TextPrinter *win)
{
    const uint8_t *tpl = win_template(win);

    return (win_u8(win, WIN_TEXTMODE) == 2u)
        || (tpl != 0 && win_u32(tpl, TPL_TILEMAP) == 0u);
}

int grid_is_tm3(TextPrinter *win)
{
    return win_u8(win, WIN_TEXTMODE) == 3u && !grid_is_buffered(win);
}

static int grid_setup(TextPrinter *win, GridTarget *t)
{
    const uint8_t *tpl = win_template(win);

    t->cx  = win_u8(win, WIN_CURSOR_X);
    t->rel = win_u8(win, WIN_CURSOR_TILE_X);
    t->col = t->cx + t->rel;
    t->buffered = grid_is_buffered(win);
    t->base = t->buffered ? win_u32(win, WIN_TILE_DATA)
                          : (tpl ? *(const uint32_t *)(const void *)(tpl + TPL_TILE_DATA) : 0u);
    return t->base != 0u && t->col < GRID_COLS_PER_SEG;
}

/* =====================================================================
 * §3 4bpp 读写原语（GBA VRAM 禁止 byte 写，一律 32bit）
 * ===================================================================== */
static void grid_pair_load(uint8_t *p, uint32_t addr)
{
    uint32_t *d = (uint32_t *)(void *)p;
    const uint32_t *s = (const uint32_t *)(const void *)(uintptr_t)addr;
    unsigned i;

    for (i = 0u; i < GRID_PAIR_BYTES / 4u; ++i)
        d[i] = s[i];
}

static void grid_pair_store(const uint8_t *p, uint32_t addr)
{
    uint32_t *d = (uint32_t *)(void *)(uintptr_t)addr;
    const uint32_t *s = (const uint32_t *)(const void *)p;
    unsigned i;

    for (i = 0u; i < GRID_PAIR_BYTES / 4u; ++i)
        d[i] = s[i];
}

/* tm3：上半片在 tile t，下半片在 t+30，不是连续 64B */
static void grid_half_load(uint8_t *p, uint32_t addr)
{
    uint32_t *d = (uint32_t *)(void *)p;
    const uint32_t *s = (const uint32_t *)(const void *)(uintptr_t)addr;
    unsigned i;

    for (i = 0u; i < GRID_PAIR_BYTES / 8u; ++i)
        d[i] = s[i];
}

static void grid_half_store(const uint8_t *p, uint32_t addr)
{
    uint32_t *d = (uint32_t *)(void *)(uintptr_t)addr;
    const uint32_t *s = (const uint32_t *)(const void *)p;
    unsigned i;

    for (i = 0u; i < GRID_PAIR_BYTES / 8u; ++i)
        d[i] = s[i];
}

static void grid_tm3_load_col(uint8_t *p, uint32_t base, uint16_t t)
{
    grid_half_load(p, base + 32u * (uint32_t)t);
    grid_half_load(p + GRID_PAIR_BYTES / 2u,
                   base + 32u * (uint32_t)(t + GRID_TM3_ROW_STRIDE));
}

static void grid_tm3_store_col(const uint8_t *p, uint32_t base, uint16_t t)
{
    grid_half_store(p, base + 32u * (uint32_t)t);
    grid_half_store(p + GRID_PAIR_BYTES / 2u,
                    base + 32u * (uint32_t)(t + GRID_TM3_ROW_STRIDE));
}

/* 4bpp 低半字节 = 左像素 */
static uint8_t grid_pair_px(const uint8_t *p, unsigned x, unsigned y)
{
    unsigned off = ((y >= 8u) ? 32u : 0u) + (y & 7u) * 4u + ((x & 7u) >> 1);
    uint8_t b = p[off];

    return (x & 1u) ? (uint8_t)(b >> 4) : (uint8_t)(b & 0xFu);
}

static void grid_pair_set(uint8_t *p, unsigned x, unsigned y, uint8_t v)
{
    unsigned off = ((y >= 8u) ? 32u : 0u) + (y & 7u) * 4u + ((x & 7u) >> 1);
    uint8_t b = p[off];

    if (x & 1u)
        p[off] = (uint8_t)((b & 0x0Fu) | (uint8_t)(v << 4));
    else
        p[off] = (uint8_t)((b & 0xF0u) | (uint8_t)(v & 0xFu));
}

/* 字库 128B = TL(0) BL(32) TR(64) BR(96)，16×16 槽 */
static uint8_t grid_glyph_px(const uint8_t *g, unsigned x, unsigned y)
{
    unsigned tile = (x >> 3) * 2u + (y >> 3);
    unsigned off = tile * 32u + (y & 7u) * 4u + ((x & 7u) >> 1);
    uint8_t b = g[off];

    return (x & 1u) ? (uint8_t)(b >> 4) : (uint8_t)(b & 0xFu);
}

static void grid_copy32(uint8_t *dst, const uint8_t *src)
{
    uint32_t *d = (uint32_t *)(void *)dst;
    const uint32_t *s = (const uint32_t *)(const void *)src;
    unsigned i;

    for (i = 0u; i < 8u; ++i)
        d[i] = s[i];
}

static void grid_pair_fill(uint8_t *p, uint8_t bg)
{
    uint32_t *d = (uint32_t *)(void *)p;
    uint32_t v = (uint32_t)bg * 0x11111111u;
    unsigned i;

    for (i = 0u; i < GRID_PAIR_BYTES / 4u; ++i)
        d[i] = v;
}

/* =====================================================================
 * §4 tile 落址
 * ===================================================================== */
static unsigned grid_cursor_ty(TextPrinter *win)
{
    return (unsigned)win_u8(win, WIN_CURSOR_Y)
         + (unsigned)win_u8(win, WIN_CURSOR_TILE_Y);
}

static uint16_t grid_tilemap_entry(const uint16_t *map, unsigned x, unsigned y)
{
    return (uint16_t)(map[y * GRID_TILEMAP_W + x] & 0x3FFu);
}

/* tm0 直写：tile = TILE_BASE + TILE_OFFSET */
static uint16_t grid_tile_linear(TextPrinter *win)
{
    return (uint16_t)((unsigned)win_u16(win, WIN_TILE_BASE)
                    + (unsigned)win_u16(win, WIN_TILE_OFFSET));
}

/* tm3 线性：tile = TB + 2 + (curX + wpx>>3) + 30*(curY+curTY) */
static uint16_t grid_tile_tm3(TextPrinter *win, unsigned wpx)
{
    unsigned x = (unsigned)win_u8(win, WIN_CURSOR_X) + (wpx >> 3);
    unsigned y = grid_cursor_ty(win);

    return (uint16_t)((unsigned)win_u16(win, WIN_TILE_BASE) + 2u
                    + x + GRID_TM3_ROW_STRIDE * y);
}

/* tm3 像素游标存 WIN_TILE_OFFSET（tm3 原版不读该字段） */
unsigned grid_tm3_wpx(const TextPrinter *win)
{
    return win_u16(win, WIN_TILE_OFFSET);
}

void grid_tm3_wpx_set(TextPrinter *win, unsigned px)
{
    win_set_u16(win, WIN_TILE_OFFSET, (uint16_t)px);
}

/* =====================================================================
 * §5 颜色与字库
 * ===================================================================== */
static uint8_t grid_fg(TextPrinter *win)
{
    return win_u8(win, WIN_COLOR_C);
}

static uint8_t grid_shadow(TextPrinter *win)
{
    return win_u8(win, WIN_COLOR_E);
}

static uint8_t grid_bg(TextPrinter *win)
{
    const uint8_t *tpl = win_template(win);

    if (win_u8(win, WIN_TEXTMODE) == 0u)
        return win_u8(win, WIN_COLOR_D);
    if (win_u8(win, WIN_TEXTMODE) == 2u)
        return win_u8(win, WIN_COLOR_D);
    if (tpl)
        return tpl[6];
    return win_u8(win, WIN_COLOR_D);
}

void grid_font_select(uint8_t font_num, GridFontSel *s)
{
    if (font_num == 2u || font_num == 4u) {
        s->data = (const uint8_t *)(uintptr_t)ADDR_FONT_CHS_SMALL;
        s->advance = CHS_GLYPH_ADVANCE_SMALL;
        s->ink_w = CHS_INK_SMALL_W;
        s->ink_h = CHS_INK_SMALL_H;
        s->pad = CHS_INK_SMALL_TOP;
    } else {
        s->data = (const uint8_t *)(uintptr_t)GRID_FONT_NORMAL;
        s->advance = CHS_GLYPH_ADVANCE_PX;
        s->ink_w = GRID_INK_W;
        s->ink_h = CHS_INK_NORMAL_H;
        s->pad = CHS_INK_NORMAL_TOP;
    }
    s->dual = (s->data == (const uint8_t *)(uintptr_t)ADDR_FONT_CHS_SMALL)
           || (s->data == (const uint8_t *)(uintptr_t)ADDR_FONT_CHS_NORMAL);
}

/* =====================================================================
 * §6 流宽度（导出给 MapNamePopup 等复用）
 * ===================================================================== */
uint32_t GetStringWidth(const uint8_t *buf, uint32_t max_bytes)
{
    uint32_t w = 0u;
    uint32_t i = 0u;

    if (!buf)
        return 0u;
    while (i < max_bytes) {
        uint8_t c = buf[i];

        if (c == 0xFFu)
            break;
        if (c == 0xFEu || c == 0xFBu) {
            w = 0u;
            ++i;
            continue;
        }
        if (c == 0xFCu) {
            uint8_t t = (i + 1u < max_bytes) ? buf[i + 1u] : 0u;

            i += 2u + fc_arg_count(t);
            continue;
        }
        if (c == 0xF7u && i + 1u < max_bytes && buf[i + 1u] == 0u) {
            w += CHS_GLYPH_ADVANCE_PX;
            i += 4u;
            continue;
        }
        if (c >= PCS_CTRL_BASE) {
            ++i;
            continue;
        }
        w += CHS_GLYPH_ADVANCE_JP_PX;
        ++i;
    }
    return w;
}

/* =====================================================================
 * §7 一行 8px 像素列的读取（含挑回上一字右缘）
 *    原 grid_load 按 textMode 分支，现拆成 4 个落址原语，由 §10 的
 *    PrintGlyph_TextModeN 选择（主文件按 textMode 分派）。
 * ===================================================================== */
static void grid_load_fill(uint8_t *p0, uint8_t *p1, uint8_t bg)
{
    grid_pair_fill(p0, bg);
    grid_pair_fill(p1, bg);
}

static void grid_load_blend(uint8_t *p0, const uint8_t *q,
                            unsigned phase, uint8_t bg)
{
    unsigned x, y;

    for (y = 0u; y < 16u; ++y) {
        for (x = 0u; x < phase && x < 8u; ++x) {
            uint8_t v = grid_pair_px(q, x, y);

            if (v != 0u && v != bg)
                grid_pair_set(p0, x, y, v);
        }
    }
}

/* tm0 / tm1：屏幕 tilemap 落址。linear=1 → tm0 线性（TB+TO）；0 → tm1 网格。 */
static void grid_load_screen(TextPrinter *win, GridTarget *t,
                             uint8_t *p0, uint8_t *p1,
                             unsigned ncols, unsigned phase, uint8_t bg,
                             unsigned wpx, int linear)
{
    uint32_t tmp[GRID_PAIR_BYTES / 4u];
    uint8_t *q = (uint8_t *)(void *)tmp;
    const uint8_t *tpl;
    const uint16_t *map;
    uint16_t t0;
    unsigned ty, hi;

    (void)wpx;
    grid_load_fill(p0, p1, bg);
    if (phase == 0u)
        return;

    tpl = win_template(win);
    t0 = linear ? grid_tile_linear(win) : TextTile_Resolve(win, t->col, ncols);
    ty = grid_cursor_ty(win);
    /* 注入式落址期间 tile 号可超过 GRID_TILE_LIMIT（专属池由界面 hook 指定）；
     * 其余情况维持 0x1F0 上限。linear(tm0) 一直是 10 位上限。 */
    hi = (linear || (!linear && TextTile_InjectActive())) ? GRID_TILE_BITS
                                                          : GRID_TILE_LIMIT;

    if (tpl) {
        map = (const uint16_t *)(const void *)(uintptr_t)win_u32(tpl, TPL_TILEMAP);
        if (map && t->col < GRID_TILEMAP_W && ty < GRID_TILEMAP_W) {
            unsigned v = grid_tilemap_entry(map, t->col, ty);

            if (v != 0u && v < hi)
                t0 = (uint16_t)v;
        }
    }
    if ((unsigned)t0 + 2u * (ncols - 1u) + 2u > hi)
        return;
    grid_pair_load(q, t->base + 32u * t0);
    grid_load_blend(p0, q, phase, bg);
}

static void grid_load_tm0(TextPrinter *win, GridTarget *t,
                          uint8_t *p0, uint8_t *p1,
                          unsigned ncols, unsigned phase, uint8_t bg,
                          unsigned wpx)
{
    grid_load_screen(win, t, p0, p1, ncols, phase, bg, wpx, 1);
}

static void grid_load_tm1(TextPrinter *win, GridTarget *t,
                          uint8_t *p0, uint8_t *p1,
                          unsigned ncols, unsigned phase, uint8_t bg,
                          unsigned wpx)
{
    grid_load_screen(win, t, p0, p1, ncols, phase, bg, wpx, 0);
}

/* tm3：像素游标 + 30 tile 行距，上下半片不连续。 */
static void grid_load_tm3(TextPrinter *win, GridTarget *t,
                          uint8_t *p0, uint8_t *p1,
                          unsigned ncols, unsigned phase, uint8_t bg,
                          unsigned wpx)
{
    uint32_t tmp[GRID_PAIR_BYTES / 4u];
    uint8_t *q = (uint8_t *)(void *)tmp;
    uint16_t t3;
    unsigned extra;

    grid_load_fill(p0, p1, bg);
    if (phase == 0u)
        return;

    t3 = grid_tile_tm3(win, wpx);
    extra = (ncols > 1u) ? 1u : 0u;
    if ((unsigned)t3 + GRID_TM3_ROW_STRIDE + extra >= GRID_TM3_TILE_LIMIT)
        return;
    grid_tm3_load_col(q, t->base, t3);
    grid_load_blend(p0, q, phase, bg);
}

/* tm2 / 模板 tilemap=NULL：从 win[0x20] 缓冲直读。 */
static void grid_load_tm2(TextPrinter *win, GridTarget *t,
                          uint8_t *p0, uint8_t *p1,
                          unsigned ncols, unsigned phase, uint8_t bg,
                          unsigned wpx)
{
    uint32_t tmp[GRID_PAIR_BYTES / 4u];
    uint8_t *q = (uint8_t *)(void *)tmp;
    uint32_t addr;

    (void)t;
    (void)ncols;
    (void)wpx;
    grid_load_fill(p0, p1, bg);
    if (phase == 0u)
        return;

    addr = win_u32(win, WIN_TILE_DATA);
    grid_pair_load(q, addr);
    grid_load_blend(p0, q, phase, bg);
}

/* =====================================================================
 * §9 发射：把 p0/p1 写入 VRAM/缓冲，并按落址 mode 推进游标
 *    原 grid_emit 按 textMode 分支，现拆成 4 个 mode 原语（tm0/tm1/tm2/tm3）。
 * ===================================================================== */
/* tm0：tile = TB + TILE_OFFSET，TILE_OFFSET += 2*delta。 */
static void grid_emit_tm0(TextPrinter *win, GridTarget *t,
                          const uint8_t *p0, const uint8_t *p1,
                          unsigned ncols, unsigned delta, unsigned phase,
                          unsigned width_px, unsigned adv_px)
{
    uint16_t lt = grid_tile_linear(win);
    unsigned c;

    (void)phase;
    (void)width_px;
    (void)adv_px;
    if ((unsigned)lt + 2u * ncols > GRID_TILE_BITS) {
        win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
        return;
    }
    grid_pair_store(p0, t->base + 32u * lt);
    if (ncols > 1u)
        grid_pair_store(p1, t->base + 32u * (lt + 2u));
    for (c = 0u; c < ncols; ++c) {
        win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + c));
        UpdateTilemap_PreserveCursorX(win,
            (uint16_t)(lt + 2u * c), (uint16_t)(lt + 2u * c + 1u));
    }
    win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
    win_set_u16(win, WIN_TILE_OFFSET,
                (uint16_t)(win_u16(win, WIN_TILE_OFFSET) + 2u * delta));
}

/* tm1：TextTile_Resolve 落址 + tilemap 表项。 */
static void grid_emit_tm1(TextPrinter *win, GridTarget *t,
                          const uint8_t *p0, const uint8_t *p1,
                          unsigned ncols, unsigned delta, unsigned phase,
                          unsigned width_px, unsigned adv_px)
{
    uint16_t t0 = TextTile_Resolve(win, t->col, ncols);
    unsigned c;
    unsigned limit = TextTile_InjectActive() ? GRID_TILE_BITS : GRID_TILE_LIMIT;

    (void)phase;
    (void)width_px;
    (void)adv_px;
    if ((unsigned)t0 + 2u * (ncols - 1u) + 2u > limit) {
        win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
        return;
    }
    grid_pair_store(p0, t->base + 32u * t0);
    if (ncols > 1u)
        grid_pair_store(p1, t->base + 32u * (t0 + 2u));
    for (c = 0u; c < ncols; ++c) {
        win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->col + c - t->cx));
        UpdateTilemap_PreserveCursorX(win,
            (uint16_t)(t0 + 2u * c), (uint16_t)(t0 + 2u * c + 1u));
    }
    win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
}

/* tm2：win[0x20] 缓冲直写，按像素步进推进缓冲指针。 */
static void grid_emit_tm2(TextPrinter *win, GridTarget *t,
                          const uint8_t *p0, const uint8_t *p1,
                          unsigned ncols, unsigned delta, unsigned phase,
                          unsigned width_px, unsigned adv_px)
{
    uint32_t addr = win_u32(win, WIN_TILE_DATA);
    unsigned i;
    unsigned w0 = width_px >> 3;
    unsigned w1 = (width_px + adv_px) >> 3;
    uint32_t step = (uint32_t)(w1 - w0);

    (void)phase;
    for (i = GRID_PAIR_BYTES * 3u / 8u; i < GRID_PAIR_BYTES; ++i)
        ((uint8_t *)(uintptr_t)(addr + i))[0] = p0[i];
    if (ncols > 1u) {
        uint8_t *q = (uint8_t *)(uintptr_t)(addr + GRID_PAIR_BYTES);

        for (i = GRID_PAIR_BYTES * 3u / 8u; i < GRID_PAIR_BYTES; ++i)
            q[i] = p1[i];
    }
    if (adv_px == 0u || step == 0u)
        step = 1u;
    win_set_u32(win, WIN_TILE_DATA, addr + GRID_PAIR_BYTES * step);
    win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
}

/* tm3：tile = TB + 2 + curX + 30*curY，像素游标存 TILE_OFFSET。 */
static void grid_emit_tm3(TextPrinter *win, GridTarget *t,
                          const uint8_t *p0, const uint8_t *p1,
                          unsigned ncols, unsigned delta, unsigned phase,
                          unsigned width_px, unsigned adv_px)
{
    uint16_t t3 = grid_tile_tm3(win, width_px);
    unsigned extra = (ncols > 1u) ? (GRID_TM3_ROW_STRIDE + 1u)
                                  : GRID_TM3_ROW_STRIDE;
    unsigned c0 = width_px >> 3;
    unsigned adv = adv_px ? adv_px : CHS_GLYPH_ADVANCE_JP_PX;

    (void)phase;
    if ((unsigned)t3 + extra >= GRID_TM3_TILE_LIMIT) {
        win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
        grid_tm3_wpx_set(win, width_px + adv);
        return;
    }
    grid_tm3_store_col(p0, t->base, t3);
    if (ncols > 1u)
        grid_tm3_store_col(p1, t->base, (uint16_t)(t3 + 1u));
    win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)c0);
    UpdateTilemap_PreserveCursorX(win, t3,
        (uint16_t)(t3 + GRID_TM3_ROW_STRIDE));
    if (ncols > 1u) {
        win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(c0 + 1u));
        UpdateTilemap_PreserveCursorX(win, (uint16_t)(t3 + 1u),
            (uint16_t)(t3 + 1u + GRID_TM3_ROW_STRIDE));
    }
    win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(c0 + ncols));
    grid_tm3_wpx_set(win, width_px + adv);
}

typedef void (*GridLoadFn)(TextPrinter *win, GridTarget *t,
                           uint8_t *p0, uint8_t *p1,
                           unsigned ncols, unsigned phase, uint8_t bg,
                           unsigned wpx);
typedef void (*GridEmitFn)(TextPrinter *win, GridTarget *t,
                           const uint8_t *p0, const uint8_t *p1,
                           unsigned ncols, unsigned delta, unsigned phase,
                           unsigned width_px, unsigned adv_px);
typedef void (*GridSpaceFn)(TextPrinter *win);
typedef void (*GridSkipFn)(TextPrinter *win, GridTarget *t,
                           unsigned delta, unsigned wpx);

/* 每个 textMode 的落址组合（pokeruby sPrintGlyphFuncs[textMode] 的 mode 后端）。 */
typedef struct {
    GridLoadFn load;
    GridEmitFn emit;
    GridSpaceFn space;
    GridSkipFn skip;
} GridModeOps;

/* =====================================================================
 * §10 两个绘制核心（合成像素）+ 每个 textMode 的入口
 * ===================================================================== */
/* 空格（PCS 0x00）：buffered(tm2) 真刷空白字模；tm1 按日版语义写空白表项。 */
static void grid_space_tm2(TextPrinter *win)
{
    uint32_t addr = win_u32(win, WIN_TILE_DATA);
    uint32_t v = (uint32_t)grid_bg(win) * 0x11111111u;
    uint32_t *d = (uint32_t *)(uintptr_t)addr;
    unsigned i;

    for (i = 0u; i < GRID_PAIR_BYTES / 4u; ++i)
        d[i] = v;
    win_set_u32(win, WIN_TILE_DATA, addr + GRID_PAIR_BYTES);
}

static void grid_space_tm0(TextPrinter *win)
{
    win_set_u8(win, WIN_CURSOR_TILE_X,
               (uint8_t)(win_u8(win, WIN_CURSOR_TILE_X) + 1u));
    win_set_u16(win, WIN_TILE_OFFSET,
                (uint16_t)(win_u16(win, WIN_TILE_OFFSET) + 2u));
}

/* tm1 空格 = 日版共有行为：pokeruby src/text.c PrintNextChar 只提前处理控制码，
 * 空格 glyph 0 也走 sPrintGlyphFuncs[textMode]；textMode 1 的
 * PrintGlyph_TextMode1 调 WriteGlyphTilemap_Font0_Font3(win, 0)，它
 *   buffer[0] = tileDataStartOffset + 0 | palette;
 *   buffer[32] = tileDataStartOffset + 1 | palette;
 * 即写 TB/TB+1 空白表项（origin 实测 entry=0x2001），随后 cursorX += 8。
 * 我们此前只推进游标不写，导致之前画在该格的旧字留下（两位数等级的第二位）。
 * 这里照日版原样写，不加相位/视口判据；日版只有一个 if(buffer)，由
 * UpdateTilemap 内部处理。 */
static void grid_space_tm1(TextPrinter *win)
{
    uint16_t tb = win_u16(win, WIN_TILE_BASE);

    UpdateTilemap_PreserveCursorX(win, tb, (uint16_t)(tb + 1u));
    win_set_u8(win, WIN_CURSOR_TILE_X,
               (uint8_t)(win_u8(win, WIN_CURSOR_TILE_X) + 1u));
}

static void grid_space_tm3(TextPrinter *win)
{
    unsigned wpx;

    win_set_u8(win, WIN_CURSOR_TILE_X,
               (uint8_t)(win_u8(win, WIN_CURSOR_TILE_X) + 1u));
    wpx = grid_tm3_wpx(win) + CHS_GLYPH_ADVANCE_JP_PX;
    grid_tm3_wpx_set(win, wpx);
    win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(wpx >> 3));
}

/* 无可画字形时只推进游标：tm3 推像素游标，其余推 tile 列。 */
static void grid_skip_tm3(TextPrinter *win, GridTarget *t,
                          unsigned delta, unsigned wpx)
{
    unsigned w = wpx + CHS_GLYPH_ADVANCE_JP_PX;

    (void)t;
    (void)delta;
    grid_tm3_wpx_set(win, w);
    win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(w >> 3));
}

static void grid_skip_other(TextPrinter *win, GridTarget *t,
                            unsigned delta, unsigned wpx)
{
    (void)wpx;
    win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
}

static const GridModeOps sOpsTm0 = {
    grid_load_tm0, grid_emit_tm0, grid_space_tm0, grid_skip_other
};
static const GridModeOps sOpsTm1 = {
    grid_load_tm1, grid_emit_tm1, grid_space_tm1, grid_skip_other
};
static const GridModeOps sOpsTm2 = {
    grid_load_tm2, grid_emit_tm2, grid_space_tm2, grid_skip_other
};
static const GridModeOps sOpsTm3 = {
    grid_load_tm3, grid_emit_tm3, grid_space_tm3, grid_skip_tm3
};

static void grid_draw_chs(TextPrinter *win, uint16_t gidx, unsigned phase,
                          unsigned width_px, unsigned width_tokens,
                          const GridModeOps *ops)
{
    GridTarget t;
    uint32_t buf[(2u * GRID_PAIR_BYTES) / 4u];
    uint8_t *p0 = (uint8_t *)(void *)buf;
    uint8_t *p1 = p0 + GRID_PAIR_BYTES;
    unsigned sx, sy, ncols, delta;
    uint8_t fg, bg, sh;
    const uint8_t *g;
    unsigned adv, ink_w, ink_h, pad;
    GridFontSel sel;

    (void)width_tokens;
    grid_font_select(win_u8(win, WIN_FONTNUM_REAL), &sel);
    adv = sel.advance;
    ink_w = sel.ink_w;
    ink_h = sel.ink_h;
    pad = sel.pad;

    ncols = (phase + ink_w + 7u) >> 3;
    delta = (phase + adv) >> 3;
    if (!grid_setup(win, &t) || gidx >= GRID_GLYPH_SLOTS) {
        win_set_u8(win, WIN_CURSOR_TILE_X,
                   (uint8_t)(win_u8(win, WIN_CURSOR_TILE_X) + delta));
        return;
    }
    g = sel.data + (uint32_t)gidx * GRID_GLYPH_BYTES;
    fg = grid_fg(win);
    bg = grid_bg(win);
    sh = grid_shadow(win);

    ops->load(win, &t, p0, p1, ncols, phase, bg, width_px);
    for (sy = 0u; sy < ink_h; ++sy) {
        unsigned ty = sy + pad;

        if (ty >= 16u)
            break;
        if (!sel.dual) {
            for (sx = 0u; sx < ink_w; ++sx) {
                unsigned dx = phase + sx + 1u;
                uint8_t *p;

                if (!grid_glyph_px(g, sx, ty) || dx >= ncols * 8u)
                    continue;
                p = (dx >> 3) ? p1 : p0;
                if (ty + 1u < 16u)
                    grid_pair_set(p, dx & 7u, ty + 1u, sh);
            }
        }
        for (sx = 0u; sx < ink_w; ++sx) {
            unsigned dx = phase + sx;
            uint8_t px = grid_glyph_px(g, sx, ty);
            uint8_t *p;

            if (!px)
                continue;
            p = (dx >> 3) ? p1 : p0;
            grid_pair_set(p, dx & 7u, ty,
                          (sel.dual && px == 14u) ? sh : fg);
        }
    }
    ops->emit(win, &t, p0, p1, ncols, delta, phase, width_px, adv);
}

static int grid_pcs_is_sym(uint8_t glyph)
{
    return glyph >= SYM_GLYPH_BASE
        && (unsigned)(glyph - SYM_GLYPH_BASE) < SYM_GLYPH_COUNT;
}

static void grid_draw_pcs(TextPrinter *win, uint8_t glyph, unsigned phase,
                          unsigned width_px, const GridModeOps *ops)
{
    GridTarget t;
    uint32_t tmp[GRID_PAIR_BYTES / 4u];
    uint32_t buf[(2u * GRID_PAIR_BYTES) / 4u];
    uint8_t *gp = (uint8_t *)(void *)tmp;
    uint8_t *p0 = (uint8_t *)(void *)buf;
    uint8_t *p1 = p0 + GRID_PAIR_BYTES;
    uint8_t *up = 0;
    uint8_t *lo = 0;
    uint8_t fn, fg, bg, sh;
    int shadowed, from_sym;
    unsigned sx, sy, ncols, delta;

    ncols = (phase + CHS_GLYPH_ADVANCE_JP_PX + 7u) >> 3;
    delta = (phase + CHS_GLYPH_ADVANCE_JP_PX) >> 3;

    if (glyph == 0x00u) {
        /* buffered 窗（tm2）：空格就是「画空白字模」——必须真的把本格
         * 刷成背景色并推进 64B，否则旧数字残影留在缓冲里（BUG-5：
         * HP 377/115，Lv36 的「3」残留在 HP 首格）。这是通用打印语义，
         * 不是场景特判：日版空格走 FontFunc 画空白字模，结果相同。
         * 血条框 up 片装饰由游戏侧 MonName_HealthboxCopy 负责，渲染器
         * 只写 dn 片（见 docs/通用/13-AI编程架构门禁规范.md）。 */
        ops->space(win);
        return;
    }
    if (!grid_setup(win, &t)) {
        win_set_u8(win, WIN_CURSOR_TILE_X,
                   (uint8_t)(win_u8(win, WIN_CURSOR_TILE_X) + delta));
        return;
    }
    fn = win_u8(win, WIN_FONTNUM_REAL);
    fg = grid_fg(win);
    bg = grid_bg(win);
    sh = grid_shadow(win);
    from_sym = grid_pcs_is_sym(glyph);
    if (from_sym) {
        const uint8_t *sym = (const uint8_t *)(uintptr_t)(
            ADDR_FONT_CHS_SYM
            + (uint32_t)(glyph - SYM_GLYPH_BASE) * GRID_PAIR_BYTES);

        shadowed = 0;
        grid_copy32(gp, sym);
        grid_copy32(gp + 32u, sym + 32u);
    } else {
        shadowed = FontIsShadowed(fn);
        GetGlyphTilePointers_Origin(fn, glyph, &up, &lo);
        if (!up || !lo) {
            ops->skip(win, &t, delta, width_px);
            return;
        }
        if (shadowed) {
            grid_copy32(gp, up);
            grid_copy32(gp + 32u, lo);
        } else {
            CopyGlyph1bppTo4bpp_Origin(up, gp, 1u, 0u);
            CopyGlyph1bppTo4bpp_Origin(lo, gp + 32u, 1u, 0u);
        }
    }
    {
        unsigned i;
        int blank = 1;

        for (i = 0u; i < GRID_PAIR_BYTES; ++i) {
            uint8_t byte = gp[i];

            if ((byte & 0x0Fu) != 0u || (byte >> 4) != 0u) {
                blank = 0;
                break;
            }
        }
        if (blank) {
            ops->skip(win, &t, delta, width_px);
            return;
        }
    }

    ops->load(win, &t, p0, p1, ncols, phase, bg, width_px);
    for (sy = 0u; sy < 16u; ++sy) {
        for (sx = 0u; sx < 8u; ++sx) {
            unsigned dx = phase + sx;
            uint8_t *p = (dx >> 3) ? p1 : p0;
            uint8_t v = grid_pair_px(gp, sx, sy);
            uint8_t nv = (v == 0u) ? bg
                       : ((shadowed && v == 14u) ? sh : fg);

            grid_pair_set(p, dx & 7u, sy, nv);
        }
    }
    ops->emit(win, &t, p0, p1, ncols, delta, phase, width_px, 0u);
}

/* =====================================================================
 * §11 每个 textMode 的入口（主文件 sPrintGlyphFuncs[textMode] 指向它们）
 *
 * buffered 优先（tm2 或模板 tilemap=NULL），与拆分前的 grid_emit 判据一致。
 * tm4/5/6：当前没有任何模板使用（README §10 / 窗口静态分析 §4），按「明确
 * no-op 并记录」处理，不臆造未验证的 tilemap-only writer。
 * ===================================================================== */
static int grid_print(TextPrinter *win, uint8_t c, uint16_t gidx,
                      unsigned wpx, int is_chs, const GridModeOps *ops)
{
    if (is_chs)
        grid_draw_chs(win, gidx, wpx & 7u, wpx, 0u, ops);
    else
        grid_draw_pcs(win, c, wpx & 7u, wpx, ops);
    return 1;
}

int PrintGlyph_TextMode0(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs)
{
    const GridModeOps *ops = grid_is_buffered(win) ? &sOpsTm2 : &sOpsTm0;

    return grid_print(win, c, gidx, wpx, is_chs, ops);
}

int PrintGlyph_TextMode1(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs)
{
    const GridModeOps *ops = grid_is_buffered(win) ? &sOpsTm2 : &sOpsTm1;

    return grid_print(win, c, gidx, wpx, is_chs, ops);
}

int PrintGlyph_TextMode2(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs)
{
    /* textMode==2 时 grid_is_buffered() 恒真，直接走缓冲落址。 */
    return grid_print(win, c, gidx, wpx, is_chs, &sOpsTm2);
}

int PrintGlyph_TextMode3(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs)
{
    const GridModeOps *ops = grid_is_buffered(win) ? &sOpsTm2 : &sOpsTm3;

    return grid_print(win, c, gidx, wpx, is_chs, ops);
}

int PrintGlyph_TextMode4(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs)
{
    /* 无模板使用：明确 no-op（不绘制、不推进），见 §11 头注释。 */
    (void)win;
    (void)c;
    (void)gidx;
    (void)wpx;
    (void)is_chs;
    return 1;
}

int PrintGlyph_TextMode5(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs)
{
    (void)win;
    (void)c;
    (void)gidx;
    (void)wpx;
    (void)is_chs;
    return 1;
}

int PrintGlyph_TextMode6(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs)
{
    (void)win;
    (void)c;
    (void)gidx;
    (void)wpx;
    (void)is_chs;
    return 1;
}
