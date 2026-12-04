/* SummaryScreen_NameLayoutTiles_hook — 能力页物种名旁 ♂/♀ 的 X。
 *
 * origin（AXVJ @ 0x0809D230..）：
 *   PrintColored(name, 4, 14)
 *   gender_left = StringLength(name) + 4
 *   PrintGender(mon, gender_left, 14)
 *
 * 日版无 GetGlyphWidth/GetStringWidth，把 StringLength 字节数当 8px 格。
 * F7 中文每字 4 字节 / 12px：StringLength(火焰鸡)=12 → left=16，
 * ♂ 被推到右栏备忘（origin x≈75 / 错位 x≈131）。
 *
 * 订址桩从 bl StringLength 起接管：用 GetStringWidth 算格数后调 PrintGender。
 * D230..D254（物种名表寻址，patch-table 会改）与 D274 基址字面量不动。
 */
#include "game.h"

typedef void (*print_gender_t)(void *mon, uint32_t left, uint32_t top);

/* BUG-28：正文区只有 8px 格 8 个（tx1..8 = x8..72），球 art 左移到 0..16 后，
 * 名字 left=2（x16）可把 12px 五字（60px）摆进 x16..76。left=4 会让末字伸到
 * x92（越过边框带盖右栏）。性别 left = NAME_LEFT + tiles，五字时 = 10（x80，
 * 正压深描边），因此越界时不打印，避免在边框上画一个孤立的 ♂/♀。 */
#define NAME_LEFT  2u
#define NAME_TOP   0x0Eu
#define GENDER_LEFT_MAX 9u      /* x72 = 正文区右缘 */

void SummaryScreen_NameLayoutTiles_hook_C(const uint8_t *name, void *mon)
{
    uint32_t px = GetStringWidth(name, 64u);
    uint32_t tiles =
        (px + CHS_GLYPH_ADVANCE_JP_PX - 1u) / CHS_GLYPH_ADVANCE_JP_PX;
    uint32_t gender_left = (NAME_LEFT + tiles) & 0xFFu;
    print_gender_t print_gender = (print_gender_t)(0x0809D278u | 1u);

    if (gender_left > GENDER_LEFT_MAX)
        return;
    print_gender(mon, gender_left, NAME_TOP);
}
