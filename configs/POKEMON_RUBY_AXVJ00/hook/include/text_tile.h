/* =====================================================================================
 * text_tile.h — tm1 texMode1 tile 落址与冲突规避
 *
 * 渲染器（PrintNextChar_hook.c）只负责取字形、合成像素；本模块只回答一个问题：
 * 「这一列现在应该写哪个 tile 号」。接口保持纯函数语义 —— 不分配、不回收，
 * 每次按当前 tilemap / VRAM / 注册窗口即时判定。
 *
 * TextTile_Resolve 的返回值与旧实现 grid_tile_resolved 一致：
 *   - ncols > 1（12px 跨列）或 buffered：直接返回纯函数 tile；
 *   - 否则依次做「本格旧 tile 复用 → 占用/VRAM 判空 → BG map 重叠 → 找空闲对」。
 *
 * TextTile_Register 由 InitTextPrinter @0x08002C68 入口桩调用，登记活跃窗口，
 * 让 Resolve 能看到「同 tileData、不同 tilemap」的其它窗口。
 * ===================================================================================== */
#ifndef TEXT_TILE_H
#define TEXT_TILE_H

#include "game.h"

/* 返回本列最终落址 tile 号（不含 32*n 的字节换算）。 */
uint16_t TextTile_Resolve(TextPrinter *win, unsigned col, unsigned ncols);

/* 登记/刷新一个活跃文本窗口（按 win 指针去重）。 */
void TextTile_Register(TextPrinter *win);

/* ---------------------------------------------------------------------------------
 * 注入式落址（2026-12-10）：由「界面自己的 hook」在打印前后开启/关闭，
 * 引擎只按注入的参数落址，不认识任何窗口/场景。
 *
 * 为什么需要它：tm1 网格按 (行号&7) 分 8 段，行距不是 16px 的列表
 * （如领航员查找列表行距 24px，8 行的行号到 11）会回绕到同一段而互相覆盖。
 * 各界面 tile 占用差别很大（有的还有弹窗动态占用），空闲区只能逐界面确定，
 * 所以「用哪块 tile」由界面 hook 决定，引擎不内置任何场景规则。
 *
 * 落址规则（开启期间，仅 tm1 非缓冲窗口）：屏幕列 -> tile 对（上片 t / 下片 t+1）。
 *   col0 起的 16 个屏幕列用 col_mask 逐位挑选；被选中的列按「从小到大第几个被选中」
 *   依次领 row_base 起的第 0、1、2… 个 tile 对：
 *       idx = popcount(col_mask & ((1 << (col - col0)) - 1))
 *       tile = row_base + idx * 2
 *   shared_mask 同理，从 shared_base 起领 tile 对；用于各行内容相同的列。
 *   row_base / shared_base 由界面 hook 按行给出 —— 「这一行用哪块 tile」完全由
 *   界面 hook 决定（各界面 tile 占用不同，有的还有弹窗动态占用），
 *   引擎不内置任何窗口/场景规则，也不知道 tile 池是否连续。
 *   未被任一掩码选中的列不写专属池（沿用引擎默认落址）。
 * --------------------------------------------------------------------------------- */
#define TT_INJECT_BASE   0x0203FD04u   /* 32B：描述块，见 TextTileInject */
#define TT_INJECT_MAGIC  0x544A4931u   /* "TJI1" */

typedef struct {
    uint32_t magic;        /* == TT_INJECT_MAGIC 表示开启 */
    uint16_t col0;         /* 挑选窗口的起始屏幕列 */
    uint16_t col_mask;     /* bit n = 1：屏幕列 col0+n 领一个本行 tile 对 */
    uint16_t row_base;    /* 本行 tile 对的起始 tile 号（本窗 tileData 内） */
    uint16_t shared_mask;  /* 同 col_mask，领的是共用 tile 对 */
    uint16_t shared_base;  /* 共用 tile 对的起始 tile 号 */
    uint16_t reserved[10];
} TextTileInject;

/* 开启注入：打印期间本窗按上面的规则落址。
 * col_mask / shared_mask = 0 表示不使用该段。界面 hook 负责保证
 * row_base / shared_base 起的 tile 对在本界面未被游戏占用。 */
void TextTile_InjectBegin(uint16_t col0, uint16_t col_mask, uint16_t row_base,
                          uint16_t shared_mask, uint16_t shared_base);

/* 关闭注入：恢复引擎默认落址。界面 hook 在打印返回后必须调用。 */
void TextTile_InjectEnd(void);

/* 注入是否开启（渲染器据此把 tile 号上限从 0x1F0 放宽到 10 位）。 */
int TextTile_InjectActive(void);

#endif /* TEXT_TILE_H */
