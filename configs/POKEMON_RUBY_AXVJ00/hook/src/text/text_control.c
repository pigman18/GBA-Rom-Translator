/* =====================================================================================
 * text_control.c — 控制码状态机（从 PrintNextChar_hook.c 原样搬出）
 *
 * 只做控制码解释：FA / FB / FC / FD / FE / FF 与 FC 扩展码跳表。
 * 字形取址、tile 落址、像素合成都留在 PrintNextChar_hook.c。
 * ===================================================================================== */
#include "game.h"
#include "text_control.h"

#define TPL_DEFAULT_FONT 0x08

/* FC 扩展控制码（日版跳表 @0x0800313C，16 项） */
#define FC_FG            1u
#define FC_BG            2u
#define FC_SHADOW        3u
#define FC_ALLCOLORS     4u
#define FC_PALETTE       5u
#define FC_FONT          6u
#define FC_DEFAULTFONT   7u
#define FC_PAUSE         8u
#define FC_WAITBUTTON    9u
#define FC_WAITSOUND     10u
#define FC_PLAYBGM       11u
#define FC_PLAYSE        12u
#define FC_ESCAPE        13u
#define FC_SHIFT_TILE_X  14u
#define FC_SHIFT_TILE_Y  15u
#define FC_CLEARWINDOW   16u

/* 状态值（与日版 RunTextPrinter / ProcessTextState 一致） */
enum {
    AXV_STATE_END = 0,
    AXV_STATE_BEGIN,
    AXV_STATE_RENDER,
    AXV_STATE_WAIT_SOUND_1,
    AXV_STATE_PAUSE,
    AXV_STATE_WAIT_BUTTON,
    AXV_STATE_NEWLINE,
    AXV_STATE_PLACEHOLDER,
    AXV_STATE_WAIT_CLEAR,
    AXV_STATE_WAIT_SCROLL,
    AXV_STATE_WAIT_SOUND
};

static int grid_is_buffered(TextPrinter *win)
{
    const uint8_t *tpl = win_template(win);

    return (win_u8(win, WIN_TEXTMODE) == 2u)
        || (tpl != 0 && win_u32(tpl, TPL_TILEMAP) == 0u);
}

static int grid_is_tm3(TextPrinter *win)
{
    return win_u8(win, WIN_TEXTMODE) == 3u && !grid_is_buffered(win);
}

static void grid_tm3_wpx_set(TextPrinter *win, unsigned px)
{
    win_set_u16(win, WIN_TILE_OFFSET, (uint16_t)px);
}

static void grid_down_arrow(TextPrinter *win)
{
    win_set_u16(win, WIN_DOWN_ARROW_COUNTER, 0u);
    ((void (*)(TextPrinter *))(ADDR_DRAW_INITIAL_DOWN_ARROW_BODY | 1u))(win);
}

static int grid_ext_ctrl(TextPrinter *win, const uint8_t *text, uint16_t next)
{
    uint8_t type = text[next];
    uint16_t p = (uint16_t)(next + 1u);

    switch (type) {
    case FC_FG:
        win_set_u8(win, WIN_COLOR_C, text[p]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 2;
    case FC_BG:
        win_set_u8(win, WIN_COLOR_D, text[p]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 2;
    case FC_SHADOW:
        win_set_u8(win, WIN_COLOR_E, text[p]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 2;
    case FC_ALLCOLORS:
        win_set_u8(win, WIN_COLOR_C, text[p]);
        win_set_u8(win, WIN_COLOR_D, text[p + 1u]);
        win_set_u8(win, WIN_COLOR_E, text[p + 2u]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 3u));
        return 2;
    case FC_PALETTE:
        win_set_u8(win, WIN_PALETTE, text[p]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 2;
    case FC_FONT:
        win_set_u8(win, WIN_FONTNUM_REAL, text[p]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 2;
    case FC_DEFAULTFONT: {
        const uint8_t *tpl = win_template(win);

        win_set_u8(win, WIN_FONTNUM_REAL, tpl ? tpl[TPL_DEFAULT_FONT] : 0u);
        win_set_u16(win, WIN_TEXT_INDEX, p);
        return 2;
    }
    case FC_PAUSE:
        win_set_u8(win, WIN_DELAY, text[p]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        win_set_u16(win, WIN_STATE, AXV_STATE_PAUSE);
        return 2;
    case FC_WAITBUTTON:
        win_set_u16(win, WIN_TEXT_INDEX, p);
        win_set_u16(win, WIN_STATE, AXV_STATE_WAIT_BUTTON);
        return 2;
    case FC_WAITSOUND:
        win_set_u16(win, WIN_TEXT_INDEX, p);
        win_set_u16(win, WIN_STATE, AXV_STATE_WAIT_SOUND);
        return 2;
    case FC_PLAYBGM:
        ((void (*)(uint32_t))(ADDR_PLAY_BGM | 1u))(
            (uint32_t)text[p] | ((uint32_t)text[p + 1u] << 8));
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 2u));
        return 2;
    case FC_PLAYSE:
        ((void (*)(uint32_t))(ADDR_PLAY_SE | 1u))(
            (uint32_t)text[p] | ((uint32_t)text[p + 1u] << 8));
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 2u));
        return 2;
    case FC_ESCAPE:
        win_set_u16(win, WIN_TEXT_INDEX, p);
        return 1;
    case FC_SHIFT_TILE_X:
        win_set_u8(win, WIN_CURSOR_TILE_X,
                   (uint8_t)(win_u8(win, WIN_CURSOR_TILE_X) + text[p]));
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 1;
    case FC_SHIFT_TILE_Y:
        win_set_u8(win, WIN_CURSOR_TILE_Y,
                   (uint8_t)(win_u8(win, WIN_CURSOR_TILE_Y) + text[p]));
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 1;
    case FC_CLEARWINDOW:
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 2u));
        return 2;
    case 0x11u:
    case 0x12u:
    case 0x13u:
    case 0x14u:
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 2;
    case 0x15u:
    case 0x16u:
        return 0u;
    default:
        return 0u;
    }
}

/* FC 扩展码的参数字节数（日版跳表 0x0800313C 16 项）。
 * 宽度扫描与控制码状态机共用同一张表，避免三处不同步。 */
unsigned fc_arg_count(uint8_t t)
{
    switch (t) {
    case FC_FG: case FC_BG: case FC_SHADOW: case FC_PALETTE:
    case FC_FONT: case FC_PAUSE: case FC_SHIFT_TILE_X:
    case FC_SHIFT_TILE_Y: case FC_ESCAPE:
    case 0x11u: case 0x12u: case 0x13u: case 0x14u:
        return 1u;
    case FC_ALLCOLORS: return 3u;
    case FC_PLAYBGM: case FC_PLAYSE: return 2u;
    default: return 0u;   /* FC_CLEARWINDOW(0x0F) 与 0x15/0x16 */
    }
}

int grid_control(TextPrinter *win, uint8_t c, uint16_t next)
{
    switch (c) {
    case 0xFA:
        grid_down_arrow(win);
        win_set_u16(win, WIN_STATE, AXV_STATE_WAIT_SCROLL);
        return 2;
    case 0xFB:
        grid_down_arrow(win);
        win_set_u16(win, WIN_STATE, AXV_STATE_WAIT_CLEAR);
        if (grid_is_tm3(win))
            grid_tm3_wpx_set(win, 0u);
        return 2;
    case 0xFC: {
        const uint8_t *text =
            (const uint8_t *)(uintptr_t)win_u32(win, WIN_TEXT_PTR);

        return grid_ext_ctrl(win, text, next);
    }
    case 0xFD:
        win_set_u16(win, WIN_STATE, AXV_STATE_PLACEHOLDER);
        return 2;
    case 0xFE:
        win_set_u16(win, WIN_STATE, AXV_STATE_NEWLINE);
        if (grid_is_tm3(win))
            grid_tm3_wpx_set(win, 0u);
        return 2;
    case 0xFF:
        win_set_u16(win, WIN_STATE, AXV_STATE_END);
        return 0;
    default:
        return 1;
    }
}
