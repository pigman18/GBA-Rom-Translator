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

/* 详情第一行（名字+性别+Lv）：名字字段统一补到 72px。
 *
 * 原版构造器 0x080EF614 按「字节」补位：名字不足 4 字节时补 0x00 到 6 字节
 * （名字+分隔=48px）。中文 F7 名是 4B/字，3/4/5 字分别 36/48/60px：
 *   3 字 → 后段左移 12px，Lv 图标（固定 x21）压到引导空格/数字上；
 *   5 字 → 后段右移 12px，图标压到性别/斜杠上，性别消失、数字被裁。
 * 名字统一补到 72px（12px 空白字模 F7 00 01 F8），性别 tx22、斜杠 tx23、
 * 图标 tx24、数字 tx25 起。数字域只保留实际数字，不再补尾部 0x00：
 * 这些空格会落到 tx26（右边框）/tx27（标记 tab），表现为右上角白框。
 * Lv 图标列不再固定：本 hook 按本行字段宽度算列写入 EWRAM 邮箱，
 * patches/search_detail_tail.asm 的小桩在 0x080EB466 读它替换原版 x21。 */
#define DETAIL_NAME_FIELD_MIN 48u   /* 原版名字+分隔的固定字段宽度 */
#define DETAIL_NAME_FIELD_PX  72u   /* 第一行名字字段：72px，图标列 24 */
#define DETAIL_LINE2_FIELD_PX 60u   /* 第二行物种名最大宽度：5 字 × 12px */
#define DETAIL_BUF_LIMIT    64u
#define DETAIL_BLANK_0 0xF7u
#define DETAIL_BLANK_1 0x00u
#define DETAIL_BLANK_2 0x01u
#define DETAIL_BLANK_3 0xF8u

/* 本行固定 Lv 图标应画的 tile 列（绝对列号，窗口 left=13）。
 * 详情绘制函数 0x080EB428 的第一行与两个入口（查找详情 / 队伍详情）共用；
 * 打印 hook 在这里留下本行的列号，patches/search_detail_tail.asm 的
 * 小桩在 0x080EB466 读它替换原版 movs r1,#21。
 * 0x0203FC00..0x0203FDFF 已由 text_tile.c 验证恒零；descriptor 用到
 * 0x0203FD04..0x0203FD23，0x0203FD30（图标列）与 0x0203FD40（第二行
 * 物种名补位缓冲）未被占用。 */
#define DETAIL_ICON_COL_ADDR 0x0203FD30u
#define DETAIL_ICON_COL_DEFAULT 21u
#define DETAIL_LINE_LEFT_TILE 13u
#define DETAIL_LINE2_BUF_ADDR 0x0203FD40u
#define DETAIL_LINE2_MAX     48u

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
        /* 第二行是物种名（F7 中文）。返回列表或用方向键切换条目时，
         * 上一只更长的物种名尾部会残留（穿山王 → 穿山王子）。把名字补到
         * 60px（5 字，最长物种名）再打印，空白字模清掉旧字符。
         * 缓冲放 EWRAM：game.bin 的 C 静态在 ROM，写入无效。 */
        if (disp[0] == DETAIL_BLANK_0 && disp[1] == 0x00u
            && GetStringWidth(disp, DETAIL_LINE2_MAX) <= DETAIL_LINE2_FIELD_PX) {
            uint8_t *buf = (uint8_t *)(uintptr_t)DETAIL_LINE2_BUF_ADDR;
            unsigned width = GetStringWidth(disp, DETAIL_LINE2_MAX);
            unsigned ti = 0u;
            unsigned i;

            for (i = 0u; i < DETAIL_LINE2_MAX && disp[i] != 0xFFu; ++i)
                buf[ti++] = disp[i];
            if (disp[i] == 0xFFu) {
                while (width < DETAIL_LINE2_FIELD_PX) {
                    buf[ti++] = DETAIL_BLANK_0;
                    buf[ti++] = DETAIL_BLANK_1;
                    buf[ti++] = DETAIL_BLANK_2;
                    buf[ti++] = DETAIL_BLANK_3;
                    width += 12u;
                }
                buf[ti++] = 0xFFu;
                ((PokeNav_PrintTextFn)(ADDR_MENU_PRINT_TEXT | 1u))(
                    buf, DETAIL_LINE_LEFT, DETAIL_LINE_TOP);
                return;
            }
        }

        ((PokeNav_PrintTextFn)(ADDR_MENU_PRINT_TEXT | 1u))(
            disp, DETAIL_LINE_LEFT, DETAIL_LINE_TOP);
    }
}

/* entry.s 在 0x080EB442（原版 bl Menu_PrintText(unk882D[index],13,1)）调用：
 *   r0 = buf。只重建「以 F7 中文名开头」的行；英文/日文昵称保持原逻辑。
 *
 * 缓冲格式（构造器 0x080EF614）：
 *   name... 00 FC05 性别 FC05 02 BA 00 数字0..3 00 00 FF
 * 说明：0x00 是分隔/空格；FC05 改调色板；性别为 0B B5/0C B6；BA 是斜杠；
 * 数字域固定 5 字节（引导空格 + 3 位 + 1 尾空格）。
 *
 * 幂等：每次打印前都可能再次经过这里；先剥掉上一次补的末尾空白字模
 * （F7 00 01 F8，gidx 248 字库全 0 槽，真实名字不会用它），再按宽度重补。 */
void PokeNav_SearchDetailName_Hook_C(uint8_t *buf)
{
    volatile uint8_t *icon_col =
        (volatile uint8_t *)(uintptr_t)DETAIL_ICON_COL_ADDR;
    uint8_t tmp[DETAIL_BUF_LIMIT];
    const uint8_t *p;
    const uint8_t *name_start;
    const uint8_t *suffix;
    unsigned name_bytes;
    unsigned width;
    unsigned ti = 0u;
    unsigned i;

    *icon_col = DETAIL_ICON_COL_DEFAULT;
    if (!buf)
        return;

    /* 找名字结尾（F7 00 hi lo 4 字节；0x20..0xFA 单字节；遇 0x00/控制码停）。 */
    name_start = buf;
    p = buf;
    while (p + 3u < buf + DETAIL_BUF_LIMIT) {
        if (p[0] == 0xF7u && p[1] == 0x00u) {
            p += 4u;
            continue;
        }
        if (p[0] >= 0x20u && p[0] < 0xFAu) {
            ++p;
            continue;
        }
        break;
    }

    /* 名字后应有一个 0x00 分隔，再是 FC05 尾巴。 */
    suffix = p;
    while (suffix < buf + DETAIL_BUF_LIMIT && *suffix != 0xFCu)
        ++suffix;
    if (suffix >= buf + DETAIL_BUF_LIMIT || *suffix != 0xFCu)
        return;                        /* 空行/蛋：图标保持原版列 */

    if (buf[0] != DETAIL_BLANK_0 || buf[1] != 0x00u) {
        /* 英文/日文昵称：不重排名字，按原字段宽度（名字+补位+分隔，均 8px）
         * 算固定图标列。48px 字段（5 字节名）保持原版 x21 与尾部清格；
         * 更长的名字按实际宽度右移，并把数字域尾部 0x00 全部去掉，
         * 避免空格落到 tx26/27 的边框/标记 tab。 */
        width = GetStringWidth(buf, (uint32_t)(suffix - buf));
        if (width > DETAIL_NAME_FIELD_MIN) {
            uint8_t *ff = (uint8_t *)suffix;

            while (ff < buf + DETAIL_BUF_LIMIT && *ff != 0xFFu)
                ++ff;
            if (ff < buf + DETAIL_BUF_LIMIT) {
                while (ff > suffix && ff[-1] == 0x00u) {
                    ff[-1] = 0xFFu;
                    --ff;
                }
            }
        }
        width = DETAIL_LINE_LEFT_TILE + ((width + 16u) >> 3);
        if (width > 31u)
            width = 31u;
        *icon_col = (uint8_t)width;
        return;
    }

    /* 剥掉上一次补的 12px 空白字模，保证重复打印不会越补越长。 */
    while ((unsigned)(p - name_start) >= 4u && p[-4] == DETAIL_BLANK_0
           && p[-3] == DETAIL_BLANK_1 && p[-2] == DETAIL_BLANK_2
           && p[-1] == DETAIL_BLANK_3) {
        p -= 4u;
    }
    name_bytes = (unsigned)(p - name_start);
    width = GetStringWidth(name_start, name_bytes);

    for (i = 0u; i < name_bytes; ++i)
        tmp[ti++] = name_start[i];

    /* 统一补到 72px：2/3/4/5 字分别补 4/3/2/1 个 12px 空白字模，
     * 性别固定在 tx22、图标 tx24（8 对齐）。 */
    while (width < DETAIL_NAME_FIELD_PX) {
        tmp[ti++] = DETAIL_BLANK_0;
        tmp[ti++] = DETAIL_BLANK_1;
        tmp[ti++] = DETAIL_BLANK_2;
        tmp[ti++] = DETAIL_BLANK_3;
        width += 12u;
    }

    /* 跳过原 0x00 分隔，从 FC05 尾巴开始拷到 FF。 */
    for (i = 0u; suffix + i < buf + DETAIL_BUF_LIMIT && ti + 1u < DETAIL_BUF_LIMIT;
         ++i) {
        uint8_t c = suffix[i];

        tmp[ti++] = c;
        if (c == 0xFFu)
            break;
    }
    if (ti == 0u || tmp[ti - 1u] != 0xFFu) {
        if (ti < DETAIL_BUF_LIMIT)
            tmp[ti++] = 0xFFu;
    }

    /* 字段 >48px 时数字域尾部空格会落到 tx26（右边框）/tx27（标记 tab），
     * 表现为右上角白框；只保留实际数字，不再补尾部 0x00。
     * 字段 48px 时尾部空格在 tx23..25，是原版清数字的安全区，保留。 */
    if (width > DETAIL_NAME_FIELD_MIN) {
        while (ti >= 3u && tmp[ti - 1u] == 0xFFu && tmp[ti - 2u] == 0x00u) {
            tmp[ti - 2u] = 0xFFu;
            --ti;
        }
    }

    for (i = 0u; i < ti; ++i)
        buf[i] = tmp[i];

    /* 图标列 = 名字字段 + 性别 8px + 斜杠 8px，再换成绝对 tile 列。 */
    width = DETAIL_LINE_LEFT_TILE + ((width + 16u) >> 3);
    if (width > 31u)
        width = 31u;
    *icon_col = (uint8_t)width;
}
