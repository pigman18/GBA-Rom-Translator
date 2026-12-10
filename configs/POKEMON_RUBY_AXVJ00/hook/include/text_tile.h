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

#endif /* TEXT_TILE_H */
