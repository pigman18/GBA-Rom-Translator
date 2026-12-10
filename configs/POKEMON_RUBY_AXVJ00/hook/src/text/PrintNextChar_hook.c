/* =====================================================================================
 * PrintNextChar_hook.c — AXVJ 12px 文本渲染器（解码 + tm/fn 分发）
 *
 * 目标：只做「打印一个字符」这件事的解码与分发。控制码状态机、字形取址、
 * tile 落址、4bpp 合成、游标推进在 text_draw.c；清屏、场景判据、血条装饰、
 * 摘要标签池、训练家名映射全部不在本文件——它们属于游戏侧（见
 * docs/通用/13-AI编程架构门禁规范.md）。
 *
 * 协议（与流水线一致）：
 *   F7 00 hi lo   4B / 12px  → CHS Normal 字库，gidx = lead_adjust(hi)*256+lo
 *   PCS 单字节    1B / 8px   → 0x36..0x3E 走 CHS Sym；其余走原版 GetGlyphTilePointers
 *   FA..FF 控制码             → 原版状态机
 *
 * 分发（对齐 pokeruby sPrintGlyphFuncs[]，落址实现在 text_draw.c）：
 *   textMode 0 → 线性（TB + TILE_OFFSET，TO += 2*delta）
 *   textMode 1 → 屏幕格网格（中文 7168 字形无法预载，见 text_grid.h）
 *   textMode 2 → win[0x20] 缓冲指针，按像素步进推进
 *   textMode 3 → tile = TB + 2 + col + 30*row（线性）
 *   textMode 4/5/6 → 无模板使用，明确 no-op（见 text_draw.c §11）
 *
 *   fontNum 分派：grid_font_select(fontNum) 选 Small/Normal 字库，供流宽度累计；
 *   对应 pokeruby sWriteGlyphTilemapFuncs[fontNum] 的选择点。
 * ===================================================================================== */
#include "game.h"
#include "text_grid.h"
#include "text_control.h"
#include "text_draw.h"

/* =====================================================================
 * §6b 流宽度：从串首累计到 index 的像素宽度（tm0/tm1/tm2 的 phase 来源）
 * ===================================================================== */
static unsigned grid_width_adv(const uint8_t *text, uint16_t index, unsigned adv,
                               unsigned *tokens_out)
{
    unsigned w = 0u;
    unsigned tokens = 0u;
    uint16_t i = 0u;

    if (!text) {
        if (tokens_out)
            *tokens_out = 0u;
        return 0u;
    }
    while (i < index) {
        uint8_t c = text[i];

        if (c == 0xFFu)
            break;
        if (c == 0xFEu || c == 0xFBu) {
            w = 0u;
            tokens = 0u;
            ++i;
            continue;
        }
        if (c == 0xFCu) {
            uint8_t t = (i + 1u < index) ? text[i + 1u] : 0u;

            i = (uint16_t)(i + 2u + fc_arg_count(t));
            continue;
        }
        if (c == 0xF7u && i + 1u < index && text[i + 1u] == 0u) {
            w += adv;
            ++tokens;
            i = (uint16_t)(i + 4u);
            continue;
        }
        if (c >= PCS_CTRL_BASE) {
            ++i;
            continue;
        }
        w += CHS_GLYPH_ADVANCE_JP_PX;
        ++tokens;
        ++i;
    }
    if (tokens_out)
        *tokens_out = tokens;
    return w;
}

/* =====================================================================
 * §12 textMode 分发表（pokeruby sPrintGlyphFuncs[textMode] 同构）
 * ===================================================================== */
typedef int (*GlyphFn)(TextPrinter *win, uint8_t c, uint16_t gidx,
                       unsigned wpx, int is_chs);

static const GlyphFn sPrintGlyphFuncs[7] = {
    PrintGlyph_TextMode0,
    PrintGlyph_TextMode1,
    PrintGlyph_TextMode2,
    PrintGlyph_TextMode3,
    PrintGlyph_TextMode4,
    PrintGlyph_TextMode5,
    PrintGlyph_TextMode6,
};

/* =====================================================================
 * §13 唯一导出
 * ===================================================================== */
int PrintNextChar_Hook(TextPrinter *win)
{
    uint16_t index;
    const uint8_t *text;
    const uint8_t *p;
    uint8_t c;
    uint16_t gidx;
    unsigned wpx;
    unsigned adv;
    unsigned tm;
    GridFontSel fsel;

    if (!win)
        return 0;
    index = win_u16(win, WIN_TEXT_INDEX);
    text  = (const uint8_t *)(uintptr_t)win_u32(win, WIN_TEXT_PTR);
    if (!text)
        return 0;
    p = text + index;
    c = *p;

    /* tm3 新串首字：像素游标归零 */
    if (grid_is_tm3(win) && index == 0u
        && win_u8(win, WIN_CURSOR_TILE_X) == 0u) {
        grid_tm3_wpx_set(win, 0u);
    }

    win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(index + 1u));

    if (c >= PCS_CTRL_BASE)
        return grid_control(win, c, (uint16_t)(index + 1u));

    /* fontNum 分派：Small/Normal 选库 + advance（流宽度累计口径） */
    grid_font_select(win_u8(win, WIN_FONTNUM_REAL), &fsel);
    adv = fsel.advance;

    if (grid_is_tm3(win))
        wpx = (index == 0u && win_u8(win, WIN_CURSOR_TILE_X) == 0u)
            ? 0u : grid_tm3_wpx(win);
    else
        wpx = grid_width_adv(text, index, adv, 0);

    /* textMode 分派：sPrintGlyphFuncs[textMode]（越界归入无模板使用的 tm6） */
    tm = win_u8(win, WIN_TEXTMODE);
    if (tm >= 7u)
        tm = 6u;

    if (c == 0xF7u && p[1] == 0u) {
        gidx = (uint16_t)(GRID_LEAD_ADJUST(p[2]) * 256u + (unsigned)p[3]);
        (void)sPrintGlyphFuncs[tm](win, c, gidx, wpx, 1);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(index + 4u));
        return 1;
    }

    (void)sPrintGlyphFuncs[tm](win, c, 0u, wpx, 0);
    return 1;
}
