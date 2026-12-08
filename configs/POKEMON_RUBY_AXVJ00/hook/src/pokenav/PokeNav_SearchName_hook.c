/* PokeNav_SearchName_hook.c — 领航员「状态 → 查找」列表/详情名字接入
 *
 * 需求（用户 2026-12-08）：
 *   列表行：昵称（未改名 → 中文种族名，改名 → 昵称）。
 *   详情：第一行昵称/种族名走同一套；第二行原版是盒子名「ボックスN」，
 *         这里改成中文种族名。
 *   只接名字，不动列表/详情的排版、字号、性别/等级位置。
 *
 * 参考现有接入点：
 *   - src/common/MonName.c 的 MonName_ForDisplay(species, nickname)
 *     （未改名→中文表，改名→昵称，只读不写存档）。
 *   - 摘要/盒子/队伍等处的名字 hook 都直接查这张中文表。
 *
 * 名字构造：pokeruby sub_80F6514（JP 0x080EF614），列表与详情共用。
 *   0x080EF680  GetMonData(NICKNAME) → dest
 *   0x080EF686  StringGetEnd10(dest)
 *   0x080EF692  GetMonData(SPECIES) → r0
 *   0x080EF696  lsls r0,#16 / lsrs r6,r0,#16   ← 本 hook 在此接管
 *   r6 = species，sb(r9) = dest。entry.s 重放两条移位后调用本文件，
 *   把 dest 里的昵称换成 MonName_ForDisplay 结果，然后回 0x080EF69A。
 *
 * 详情第二行：JP 0x080EB428 是查找详情绘制函数，r4 = 行索引（0..2）。
 *   0x080EB488 原版 bl Menu_PrintText(unk88E9[index], 13, 3)；
 *   0x080EB478..0x080EB486 先算 unk88E9[index] 缓冲。
 *   本 hook 直接改用 unkD1D6[index]（sub_80F4824 写入的当前行 species），
 *   查 MonName_ForDisplay(species, NULL) 后打印；species 无效时回落原缓冲。
 *   只替换打印源，不改 unk88E9，也不碰列表/盒子数据。
 *
 * 已知不在本补丁范围：
 *   列表行 12px 中文名与 8px 性别/等级的列位置（原版 FC 13 CLEAR_TO
 *   对齐未被本引擎实现）有文字替换/叠字现象；这是布局层问题，需单独补丁。
 *
 * 只读：不写回 mon/存档，不改 PrintNextChar，不换字号。
 */
#include "game.h"

typedef void (*PokeNav_PrintTextFn)(const uint8_t *text, uint32_t left,
                                    uint32_t top);

/* gPokenavStructPtr：0x083B4BAC 存的是结构体基址。 */
#define POKENAV_BLK (*(uint8_t *const *)(uintptr_t)ADDR_POKENAV_BLK_PTR)

/* struct PokenavSub: unkD1D6[3]（u16 species），三行可见条目各一份。 */
#define POKENAV_SPECIES_OFF 0xD1D6u
#define POKENAV_ROW_COUNT   3u

/* 详情第二行打印位置（与原版 Menu_PrintText(..., 13, 3) 一致）。 */
#define DETAIL_LINE_LEFT 13u
#define DETAIL_LINE_TOP  3u

/* 名字缓冲 unk8829[3][64]；最多拷 48B，留足 5 字 F7 名 + FF。 */
#define SEARCH_NAME_MAX 48u

extern const uint8_t *MonName_ForDisplay(uint16_t species,
                                          const uint8_t *nickname);

/* entry.s 在 0x080EF696 重放 lsls/lsrs 后调用：
 *   r0 = dest（sb，unk8829[index]），r1 = species（r6）。 */
void PokeNav_SearchName_Hook_C(uint8_t *dest, uint16_t species)
{
    const uint8_t *disp;
    unsigned i;

    if (!dest)
        return;

    /* dest 此时是 StringGetEnd10 后的昵称。未改名→中文表，改名→昵称。 */
    disp = MonName_ForDisplay(species, dest);
    if (!disp || disp == dest)
        return;

    for (i = 0u; i < SEARCH_NAME_MAX; ++i) {
        dest[i] = disp[i];
        if (disp[i] == 0xFFu)
            break;
    }
}

/* entry.s 在 0x080EB488 调用：
 *   r0 = index（r4），r1 = 原版 unk88E9[index] 指针（r0 在入口处）。 */
void PokeNav_SearchDetailLine_Hook_C(uint32_t index, const uint8_t *fallback)
{
    uint8_t *blk = POKENAV_BLK;
    const uint8_t *disp = 0;
    uint16_t species = 0u;

    if (blk && index < POKENAV_ROW_COUNT) {
        species = *(const uint16_t *)(const void *)(
            blk + POKENAV_SPECIES_OFF + index * 2u);
        if (species >= 1u)
            disp = MonName_ForDisplay(species, 0);
    }

    if (!disp)
        disp = fallback;

    if (disp) {
        ((PokeNav_PrintTextFn)(ADDR_MENU_PRINT_TEXT | 1u))(
            disp, DETAIL_LINE_LEFT, DETAIL_LINE_TOP);
    }
}
