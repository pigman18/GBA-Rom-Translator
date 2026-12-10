/* TextSource_hook.c — 文本源指针映射（只读；绝不改写任何缓冲）
 *
 * 目标：save 场景玩家名（SaveBlock2 @0x02024C04 = 75 53 57 FF「ユウキ」）
 * 显示成 pin 区中文「祐树」（0x09FE0000 = F7 00 1E 91 F7 00 0C 3C FF）。
 *
 * 硬性约束（前一次失败教训）：
 *   绝不能对任意文本指针调用 TrainerName_RewriteInPlace。它会原地改写
 *   共享 EWRAM 缓冲，Menu_PrintText 的大量临时/共享串会被破坏，实测造成
 *   全屏 15000+ 像素损坏。本文件只做两件事：
 *     1) 文本指针恰好等于预设名表项地址 → 返回 pin 指针；
 *     2) 整个串恰好等于一个已登记日文名 → 返回 pin 指针。
 *   其余情况原样返回，一个字节都不改。
 *
 * 挂点：Menu_PrintText @0x0806F16C 入口（save 场景玩家名即经这里打印）。
 *   桩把 r1（text）交给本函数；只换指针，不写内存。
 */
#include <stdint.h>

extern const uint8_t *TrainerName_ForDisplayAddr(const uint8_t *p);
extern const uint8_t *TrainerName_ForDisplayText(const uint8_t *p);

#define ROM_LO   0x08000000u
#define ROM_HI   0x0A000000u
#define EWRAM_LO 0x02000000u
#define EWRAM_HI 0x02040000u
#define IWRAM_LO 0x03000000u
#define IWRAM_HI 0x03008000u

/* 内容匹配前先确认指针落在可安全读取的区域。
 * 地址匹配只比较数值，不解引用，因此不需要这个检查。 */
static int TextSource_ReadableRegion(const uint8_t *p)
{
    uintptr_t a = (uintptr_t)p;

    return (a >= ROM_LO && a < ROM_HI)
        || (a >= EWRAM_LO && a < EWRAM_HI)
        || (a >= IWRAM_LO && a < IWRAM_HI);
}

const uint8_t *TextSource_MapText(const uint8_t *text)
{
    const uint8_t *mapped;

    if (!text)
        return text;

    /* 1) 预设名表项地址精确命中：纯指针替换，不动原串。 */
    mapped = TrainerName_ForDisplayAddr(text);
    if (mapped)
        return mapped;

    /* 2) 整串就是一个已登记日文名：纯指针替换，不动原串。
     *    TrainerName_ForDisplayText 只读，且要求第 5 字节是 FF，
     *    所以「名字夹在长串中间」不会命中。 */
    if (TextSource_ReadableRegion(text)) {
        mapped = TrainerName_ForDisplayText(text);
        if (mapped)
            return mapped;
    }

    /* 其余情况原样返回。 */
    return text;
}
