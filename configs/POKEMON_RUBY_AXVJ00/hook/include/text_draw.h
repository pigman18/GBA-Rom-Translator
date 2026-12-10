/* =====================================================================================
 * text_draw.h — 4bpp 合成、tile 落址、按 textMode/fontNum 分派的绘制入口
 *
 * 主文件只做「解码 + tm/fn 分发」：PrintNextChar_Hook 按 win[0x0A]=textMode 查
 * sPrintGlyphFuncs[7]，再调用本模块导出的 PrintGlyph_TextModeN。每个入口内部
 * 按「buffered」与编码（F7 CHS / PCS）选择落址；fontNum→Small/Normal 选库由
 * grid_font_select 承担（对应 pokeruby sWriteGlyphTilemapFuncs[fontNum] 的选择点）。
 * ===================================================================================== */
#ifndef TEXT_DRAW_H
#define TEXT_DRAW_H

#include "game.h"

/* 一次打印的落址参数 */
typedef struct {
    uint32_t base;   /* VRAM 字库区基址 或 tm2 缓冲指针 */
    unsigned cx;     /* 窗左缘列 curX */
    unsigned col;    /* 绝对列 = cx + cursorTileX */
    unsigned rel;    /* 初始 cursorTileX */
    int buffered;    /* tm2 或无 tilemap */
} GridTarget;

typedef struct {
    const uint8_t *data;
    unsigned advance;
    unsigned ink_w;
    unsigned ink_h;
    unsigned pad;
    int dual;        /* 15 主墨 / 14 阴影 */
} GridFontSel;

/* fontNum → 字库档位：fontNum 2/4 走 Small，其余（含越界）走 Normal。
 * pokeruby 的 sWriteGlyphTilemapFuncs[fontNum] 是本工程 fontNum 分派的对应点。 */
void grid_font_select(uint8_t font_num, GridFontSel *s);

/* 每个 textMode 一个「打印一个字形」入口（对应 pokeruby sPrintGlyphFuncs[textMode]）。
 * c     = PCS 单字节字符（is_chs=0 时有效）
 * gidx  = F7 汉字字库槽号（is_chs=1 时有效）
 * wpx   = 本字起点像素（tm3 = 像素游标；其余 = 流宽累计）
 * is_chs= 1：F7 汉字路径；0：PCS 单字节路径 */
int PrintGlyph_TextMode0(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs);
int PrintGlyph_TextMode1(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs);
int PrintGlyph_TextMode2(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs);
int PrintGlyph_TextMode3(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs);
int PrintGlyph_TextMode4(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs);
int PrintGlyph_TextMode5(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs);
int PrintGlyph_TextMode6(TextPrinter *win, uint8_t c, uint16_t gidx,
                         unsigned wpx, int is_chs);

/* 文本流像素宽度（导出给 MapNamePopup 等复用） */
uint32_t GetStringWidth(const uint8_t *buf, uint32_t max_bytes);

/* textMode 判定与 tm3 像素游标（主文件分发用） */
int grid_is_tm3(TextPrinter *win);
unsigned grid_tm3_wpx(const TextPrinter *win);
void grid_tm3_wpx_set(TextPrinter *win, unsigned px);

#endif /* TEXT_DRAW_H */
