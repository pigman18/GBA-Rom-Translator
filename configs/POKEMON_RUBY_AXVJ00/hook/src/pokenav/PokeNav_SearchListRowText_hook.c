/* PokeNav_SearchListRowText_hook.c — 查找结果列表行：中文名补到原固定列
 *
 * 列表行函数 0x080EBCB4 调用 sub_80EF614 生成：
 *   `00 + name + 00 + FC05...性别/等级`
 * 原 builder 的补位按字节数到 >4，日文 5 个单字节字刚好；中文 F7 名
 * 3 字=12B / 4 字=16B，直接跳过补位，性别/等级列被挤到固定面板列附近。
 *
 * 这里只在列表行打印前改行缓冲，不碰 PrintNextChar、不清屏、不换字号：
 *   - 日文/非 F7 名：原样返回（完全走原逻辑）；
 *   - 中文 F7 名：把名字后的字段补到 48px（col14 起 6 个 tile）：
 *       4 字 = 48px，不补；
 *       3 字 = 36px，补一个 12px 空白字模（F7 00 00 F8，字库 248 槽全 0）；
 *     然后跳过原来的 1 字节分隔空格，直接接 FC05 性别/等级尾巴。
 *   这样性别回到 col20、`/` 到 col21、固定面板 tile 在 col22（原版的空格位）、
 *   等级到 col23，与日文 5 字行的几何一致。
 *
 * 空白字模 248 槽已扫描：字库 128B 全 0，且产物 ROM 中 F7 00 00 F8 零引用。
 */
#include "game.h"

#define ROW_BUF_LIMIT 64u
#define NAME_FIELD_PX 48u
#define BLANK_GLYPH_0 0xF7u
#define BLANK_GLYPH_1 0x00u
#define BLANK_GLYPH_2 0x00u
#define BLANK_GLYPH_3 0xF8u

void PokeNav_SearchListRowText_Hook_C(uint8_t *buf)
{
    uint8_t tmp[ROW_BUF_LIMIT];
    uint8_t *p;
    uint8_t *name_start;
    uint8_t *suffix;
    unsigned name_bytes;
    unsigned width;
    unsigned ti = 0u;
    unsigned i;

    if (!buf || buf[0] != 0x00u)
        return;
    p = buf + 1u;
    /* 只处理以 F7 中文名开头的行；英文/日文昵称保持原逻辑。 */
    if (p[0] != 0xF7u || p[1] != 0x00u)
        return;

    /* 找名字结尾（F7 4B / PCS 1B；遇到 0x00 分隔或控制码停）。
     * 宽度统一交给引擎的 GetStringWidth，避免在补丁里重写混排口径。 */
    name_start = p;
    while (p + 1u < buf + ROW_BUF_LIMIT) {
        if (p[0] == 0xF7u && p[1] == 0x00u
            && p + 3u < buf + ROW_BUF_LIMIT) {
            p += 4u;
            continue;
        }
        if (p[0] >= 0x20u && p[0] < 0xFAu) {
            ++p;
            continue;
        }
        break;
    }
    name_bytes = (unsigned)(p - name_start);
    width = GetStringWidth(name_start, name_bytes);

    /* 名字后应有一个 0x00 分隔，再是 FC05 尾巴。 */
    suffix = p;
    while (suffix < buf + ROW_BUF_LIMIT && *suffix != 0xFCu)
        ++suffix;
    if (suffix >= buf + ROW_BUF_LIMIT || *suffix != 0xFCu)
        return;

    tmp[ti++] = 0x00u;                       /* 行首空格 */
    for (i = 0u; name_start + i < p; ++i)
        tmp[ti++] = name_start[i];

    while (width < NAME_FIELD_PX) {
        if (NAME_FIELD_PX - width >= 12u) {
            tmp[ti++] = BLANK_GLYPH_0;
            tmp[ti++] = BLANK_GLYPH_1;
            tmp[ti++] = BLANK_GLYPH_2;
            tmp[ti++] = BLANK_GLYPH_3;
            width += 12u;
        } else {
            tmp[ti++] = 0x00u;
            width += 8u;
        }
    }

    /* 跳过原来的 1 字节分隔空格，从 FC05 尾巴开始拷。 */
    for (i = 0u; suffix + i < buf + ROW_BUF_LIMIT && ti + 1u < ROW_BUF_LIMIT; ++i) {
        uint8_t c = suffix[i];

        tmp[ti++] = c;
        if (c == 0xFFu)
            break;
    }
    if (ti == 0u || tmp[ti - 1u] != 0xFFu)
        tmp[ti++] = 0xFFu;

    for (i = 0u; i < ti; ++i)
        buf[i] = tmp[i];
}
