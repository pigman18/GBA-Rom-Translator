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
 *
 * 返回值语义（BUG-52 根因）：原函数返回名字占的 8px 格数（日版 = 假名字节数）。
 * 叫声页 0x0808C8EA 调用本函数后，用返回值算「の」的 left：
 *     left = 0x0B + 返回值          （0x0808C8F4 movs r2,#0xb0 / lsls #0x14）
 * 日版 フシギバナ 5 字 → left=16；本 hook 曾 `return 0`，于是「の」被放到
 * left=11（名字起点），与中文名叠加成「の妙蛙花」，表现为名字首字乱码。
 * 这里按中文实际像素宽度换回格数（ceil(px/8)），恢复调用点的几何假设。
 */
#include <stdint.h>

#define JP_TO_INDEX     0x0803CB78u   /* num -> 表内索引(0=空位)，只读 r0 */
#define MENU_PRINT_TEXT 0x0806F16Cu
#define CN_TABLE        0x089CA354u
#define CN_STRIDE       24u
#define DASH_CHAR       0xAEu
#define CJK_ADVANCE_PX  12u
#define JP_CELL_PX      8u

typedef uint32_t (*lookup_fn)(uint32_t num);
typedef void (*print_fn)(const uint8_t *str, uint32_t left, uint32_t top);

uint32_t CreateMonName_Hook(uint32_t num, uint32_t col, uint32_t row)
{
    uint8_t buf[40];
    unsigned i = 0u;
    uint32_t idx;
    uint32_t cells;

    idx = ((lookup_fn)(JP_TO_INDEX | 1u))(num);

    if (idx == 0u) {
        for (i = 0u; i < 5u; ++i)
            buf[i] = DASH_CHAR;
        buf[5] = 0xFFu;
        cells = 5u;                       /* 5 个 8px 破折号 */
    } else {
        const uint8_t *src = (const uint8_t *)(CN_TABLE + idx * CN_STRIDE);
        unsigned px = 0u;

        /* 逐字拷贝：F7 00 hi lo = 1 个 12px 汉字；其它字节 = 1 个 8px 字符。 */
        for (i = 0u; i + 1u < 36u; ) {
            uint8_t b = src[i];

            if (b == 0xFFu)
                break;
            if (b == 0xF7u && src[i + 1u] == 0x00u) {
                buf[i] = src[i];
                buf[i + 1u] = src[i + 1u];
                buf[i + 2u] = src[i + 2u];
                buf[i + 3u] = src[i + 3u];
                px += CJK_ADVANCE_PX;
                i += 4u;
            } else {
                buf[i] = b;
                px += JP_CELL_PX;
                i += 1u;
            }
        }
        buf[i] = 0xFFu;
        /* 调用点用 left = 0x0B + 返回值（8px 格）定位后面的「の」 */
        cells = (px + JP_CELL_PX - 1u) / JP_CELL_PX;
    }

    ((print_fn)(MENU_PRINT_TEXT | 1u))(buf, col, row);
    return cells;
}
