/* PokedexName_hook.c — 图鉴列表页名字列改中文（只读，不写回）
 *
 * pokeruby src/pokedex.c: CreateMonName(num, col, row)
 *   r5 = DexTableLookup(num)         ; 0x0803CB78，返回表内索引(0=空位)
 *   if r5==0: buf = "-----(0xAE×5)"; else buf = gSpeciesNames[r5] (JP, 0x081CA354 + r5*6)
 *   Menu_PrintText(buf, col, row)    ; 0x0806F16C
 *
 * 原 buf 只有 12 字节、拷贝上限 cmp #9(10B)，中文 3~5 字(12~20B)放不下 →
 * 历史「名字/数字乱」。这里整函数重实现：用 40B 缓冲，按同一索引 r5 从中文表
 * 0x089CA354 + r5*24 取整名（CN 与 JP 表同序，仅 stride 6→24）。
 *
 * 只读；存档/原表不动。col(row) 原样透传给 Menu_PrintText。
 */
#include <stdint.h>

#define JP_TO_INDEX     0x0803CB78u   /* num -> 表内索引(0=空位)，只读 r0 */
#define MENU_PRINT_TEXT 0x0806F16Cu
#define CN_TABLE        0x089CA354u
#define CN_STRIDE       24u
#define DASH_CHAR       0xAEu

typedef uint32_t (*lookup_fn)(uint32_t num);
typedef void (*print_fn)(const uint8_t *str, uint32_t left, uint32_t top);

uint32_t CreateMonName_Hook(uint32_t num, uint32_t col, uint32_t row)
{
    uint8_t buf[40];
    unsigned i = 0u;
    uint32_t idx;

    idx = ((lookup_fn)(JP_TO_INDEX | 1u))(num);

    if (idx == 0u) {
        for (i = 0u; i < 5u; ++i)
            buf[i] = DASH_CHAR;
        buf[5] = 0xFFu;
    } else {
        const uint8_t *src = (const uint8_t *)(CN_TABLE + idx * CN_STRIDE);
        for (i = 0u; i < 36u; ++i) {
            buf[i] = src[i];
            if (src[i] == 0xFFu)
                break;
        }
        if (i >= 36u)
            buf[36] = 0xFFu;
    }

    ((print_fn)(MENU_PRINT_TEXT | 1u))(buf, col, row);
    return 0u;
}
