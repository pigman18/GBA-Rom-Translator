/* =====================================================================================
 * text_control.h — 控制码状态机（FA..FF / FC 扩展码）
 *
 * 从 PrintNextChar_hook.c 原样搬出，语义与日版跳表一致：
 *   fc_arg_count    FC 扩展码的参数字节数（宽度扫描与控制码共用）
 *   grid_control    PrintNextChar_Hook 的控制码分支
 * ===================================================================================== */
#ifndef TEXT_CONTROL_H
#define TEXT_CONTROL_H

#include "game.h"

/* FC 扩展码的参数字节数（日版跳表 0x0800313C 16 项）。 */
unsigned fc_arg_count(uint8_t type);

/* 控制码状态机：返回 0 = 结束，1 = 继续，2 = 已消费（与原版一致）。 */
int grid_control(TextPrinter *win, uint8_t c, uint16_t next);

#endif /* TEXT_CONTROL_H */
