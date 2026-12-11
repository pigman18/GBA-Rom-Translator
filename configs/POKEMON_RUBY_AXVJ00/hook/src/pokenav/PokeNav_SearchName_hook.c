/* PokeNav_SearchName_hook.c — 领航员「状态 → 查找」列表/详情名字接入
 *
 * ARCH: 根因=0x080EF614 第一行按字节定字段 / 0x080EF9F4+0x080EF5BC 第二行缓冲; 用户已确认=按12文档改，第二行走游戏填充 0x080EF5BC，第一行2~4字回48px、5字单独60px
 *
 * 需求（用户 2026-12-08）：
 *   列表行：昵称（未改名 → 中文种族名，改名 → 昵称）。
 *   详情：第一行昵称/种族名走同一套；第二行原版是盒子名「ボックスN」，
 *         这里改成中文种族名。
 *
 * 名字构造：pokeruby sub_80F6514（JP 0x080EF614），列表与详情共用。
 *   0x080EF696  lsls r0,#16 / lsrs r6,r0,#16   ← 本 hook 在此接管
 *   r6 = species，sb(r9) = dest。entry.s 重放两条移位后调用本文件，
 *   把 dest 里的昵称换成 MonName_ForDisplay 结果，然后回 0x080EF69A。
 *
 * 详情第二行：JP 0x080EB428 是查找详情绘制函数，r4 = 行索引（0..2）。
 *   0x080EB488 原版 bl Menu_PrintText(unk88E9[index], 13, 3)；
 *   0x080EB478..0x080EB486 先算 unk88E9[index] 缓冲。
 *   游戏自己的构造器 0x080EF9F4 用 0x080EF5BC 把盒子名填进这个缓冲
 *   （参数 8 字节）。本 hook 改用当前行 species 的中文名，并仍调用
 *   0x080EF5BC 填进同一个缓冲，再让原版 Menu_PrintText 打印。
 *   补位/清尾由游戏自己的填充函数完成，不在本文件重写。
 *
 * 详情第一行（名字+性别+Lv）：游戏原字段是「名字+分隔 = 48px」
 *   （2~4 字中文补到 48px；固定图标 x21、数字 tx22..24 与 origin 同列）。
 *   5 字名 60px 超过该字段，单独处理：尾部改用字体自带 {Lv} 字形
 *   （charmap 0x34），关闭固定图标；1~2 位等级仍在右边框 tx26 之前。
 *
 * 只读：不写回 mon/存档，不改 PrintNextChar，不换字号。
 * 英文/日文昵称保持游戏原逻辑（长昵称的字段宽度是单独边界，不在本补丁内）。
 */
#include "game.h"

typedef void (*PokeNav_PrintTextFn)(const uint8_t *text, uint32_t left,
                                    uint32_t top);
/* 游戏自己的第二行填充：0x080EF5BC(dest, src, len)
 * 逐字节拷贝到 FF，然后把 dest 补到 len 字节（0x00 空格），末尾写 FF。 */
typedef void (*PokeNav_FillFn)(uint8_t *dest, const uint8_t *src, uint16_t len);

/* gPokenavStructPtr：0x083B4BAC 存的是结构体基址。 */
#define POKENAV_BLK (*(uint8_t *const *)(uintptr_t)ADDR_POKENAV_BLK_PTR)

/* struct PokenavSub: unkD1D6[3]（u16 species），三行可见条目各一份。 */
#define POKENAV_SPECIES_OFF 0xD1D6u
#define POKENAV_ROW_COUNT   3u

/* 详情第二行打印位置（与原版 Menu_PrintText(..., 13, 3) 一致）。 */
#define DETAIL_LINE_LEFT 13u
#define DETAIL_LINE_TOP  3u
#define DETAIL_LINE2_FIELD_PX 60u   /* 最长物种名 5 字 × 12px */
#define DETAIL_LINE2_MAX     48u    /* 物种名字节上限（缓冲 24B，含 FF） */
#define ADDR_LINE2_FILL 0x080EF5BCu /* 游戏自己的第二行填充函数 */

/* 详情第一行：原版名字+分隔字段 48px；5 字名单独 60px。 */
#define DETAIL_FIELD_PX       48u
#define DETAIL_WIDE_FIELD_PX  60u
#define DETAIL_SAFE_RIGHT_PX 104u   /* left=13 起、tx26 右边框前的 cursorX */
#define DETAIL_BUF_LIMIT      64u
#define DETAIL_BLANK_0 0xF7u
#define DETAIL_BLANK_1 0x00u
#define DETAIL_BLANK_2 0x01u
#define DETAIL_BLANK_3 0xF8u
#define DETAIL_LV_GLYPH 0x34u       /* charmap: 34={Lv} */

/* 本行固定 Lv 图标应画的 tile 列（绝对列号，窗口 left=13）。
 * 2~4 字名用原版 x21；5 字名改用 {Lv} 文本，图标列写 31（屏外）。
 * patches/search_detail_tail.asm 的小桩在 0x080EB466 读这个字节。
 * 0x0203FC00..0x0203FDFF 已由 text_tile.c 验证恒零；descriptor 用到
 * 0x0203FD04..0x0203FD23，本字节 0x0203FD30 未被占用。 */
#define DETAIL_ICON_COL_ADDR 0x0203FD30u
#define DETAIL_ICON_COL_DEFAULT 21u
#define DETAIL_ICON_COL_OFF 31u
#define DETAIL_LINE_LEFT_TILE 13u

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
        /* 第二行：把中文种族名交给游戏自己的填充函数 0x080EF5BC，
         * 填进游戏自己的 unk88E9[index] 缓冲并补到 60px。返回列表或
         * 方向键切换时，旧名字尾部由这个游戏缓冲的空格清掉。 */
        if (disp[0] == DETAIL_BLANK_0 && disp[1] == 0x00u && fallback) {
            unsigned width = GetStringWidth(disp, DETAIL_LINE2_MAX);
            unsigned bytes = 0u;

            while (bytes < DETAIL_LINE2_MAX && disp[bytes] != 0xFFu)
                ++bytes;
            if (disp[bytes] == 0xFFu && width <= DETAIL_LINE2_FIELD_PX) {
                /* 填充长度 = 名字字节 + 缺口/8（游戏函数补 0x00 空格）。 */
                unsigned fill = bytes
                    + ((DETAIL_LINE2_FIELD_PX - width + 7u) >> 3);
                if (fill <= DETAIL_LINE2_MAX) {
                    ((PokeNav_FillFn)(ADDR_LINE2_FILL | 1u))(
                        (uint8_t *)(uintptr_t)fallback, disp, (uint16_t)fill);
                    ((PokeNav_PrintTextFn)(ADDR_MENU_PRINT_TEXT | 1u))(
                        fallback, DETAIL_LINE_LEFT, DETAIL_LINE_TOP);
                    return;
                }
            }
        }

        ((PokeNav_PrintTextFn)(ADDR_MENU_PRINT_TEXT | 1u))(
            disp, DETAIL_LINE_LEFT, DETAIL_LINE_TOP);
    }
}

/* entry.s 在 0x080EB442（原版 bl Menu_PrintText(unk882D[index],13,1)）调用：
 *   r0 = buf。只接「以 F7 中文名开头」的行；英文/日文昵称走游戏原逻辑。
 *
 * 缓冲格式（构造器 0x080EF614）：
 *   name... 00 FC05 性别 FC05 02 BA 00 数字0..3 00 00 FF
 *   0x00 是分隔/空格；FC05 改调色板；性别 0B B5/0C B6；BA 是斜杠；
 *   数字域固定 5 字节（引导空格 + 3 位 + 1 尾空格）。
 *
 * 2~4 字（24/36/48px）：补到游戏原字段 48px，保留原样尾巴（含数字域
 *   清格空格）；固定图标原版 x21，数字 tx22..24，右边框 tx26 之前。
 * 5 字（60px）：不补名字；尾巴的引导空格换成字体 {Lv}，固定图标移出
 *   屏外；只保留能放进 tx25 之前的数字/空格，1~2 位等级不碰右边框。
 *
 * 幂等：先剥掉上一次补的末尾空白字模（F7 00 01 F8，gidx 248 字库全 0
 * 槽，真实名字不会用它），再按同一字段重排。 */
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
        /* 英文/日文昵称：不改名字，按游戏原字段宽度算固定图标列；
         * 字段 >48px 时数字域尾部空格会落到右边框，去掉尾部 0x00。
         * 长昵称的字段宽度是单独边界，这里只保证图标跟随字段。 */
        width = GetStringWidth(buf, (uint32_t)(suffix - buf));
        if (width > DETAIL_FIELD_PX) {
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

    if (width <= DETAIL_FIELD_PX) {
        /* 2~4 字：补到游戏原字段 48px。 */
        while (width < DETAIL_FIELD_PX) {
            tmp[ti++] = DETAIL_BLANK_0;
            tmp[ti++] = DETAIL_BLANK_1;
            tmp[ti++] = DETAIL_BLANK_2;
            tmp[ti++] = DETAIL_BLANK_3;
            width += 12u;
        }

        /* 保留游戏尾巴（引导空格 + 数字 + 清格空格）。 */
        for (i = 0u; suffix + i < buf + DETAIL_BUF_LIMIT
                    && ti + 1u < DETAIL_BUF_LIMIT; ++i) {
            uint8_t c = suffix[i];

            tmp[ti++] = c;
            if (c == 0xFFu)
                break;
        }
        if (ti == 0u || tmp[ti - 1u] != 0xFFu) {
            if (ti < DETAIL_BUF_LIMIT)
                tmp[ti++] = 0xFFu;
        }

        for (i = 0u; i < ti; ++i)
            buf[i] = tmp[i];
        *icon_col = DETAIL_ICON_COL_DEFAULT;
        return;
    }

    /* 5 字（及以上）：名字 60px，尾巴用字体 {Lv}，固定图标移出屏外。 */
    for (i = 0u; suffix + i < buf + DETAIL_BUF_LIMIT
                && ti + 1u < DETAIL_BUF_LIMIT; ++i) {
        uint8_t c = suffix[i];

        tmp[ti++] = c;
        if (c == 0xFFu)
            break;
    }
    if (ti == 0u || tmp[ti - 1u] != 0xFFu) {
        if (ti < DETAIL_BUF_LIMIT)
            tmp[ti++] = 0xFFu;
    }

    /* 把斜杠后的引导空格换成 {Lv}；尾巴格式见文件头。 */
    {
        unsigned lv = 0u;
        unsigned ff;

        for (i = 0u; i + 4u < ti; ++i) {
            if (tmp[i] == 0xFCu && tmp[i + 1u] == 0x05u
                && tmp[i + 2u] == 0x02u && tmp[i + 3u] == 0xBAu
                && tmp[i + 4u] == 0x00u) {
                tmp[i + 4u] = DETAIL_LV_GLYPH;
                lv = i + 4u;
                break;
            }
        }
        if (lv) {
            /* 数字区只保留 tx25 之前的字节；尾部 0x00 不写，避免
             * 空白落到 tx26 右边框 / tx27 标记 tab。3 位等级本身
             * 超过 4px 时保留数字，不截断。 */
            unsigned max_num = (width + 24u < DETAIL_SAFE_RIGHT_PX)
                ? ((DETAIL_SAFE_RIGHT_PX - width - 24u) >> 3) : 1u;

            if (max_num < 1u)
                max_num = 1u;
            ff = lv + 1u;
            while (ff < ti && tmp[ff] != 0xFFu)
                ++ff;
            while (ff > lv + 1u && (ff - (lv + 1u)) > max_num
                   && tmp[ff - 1u] == 0x00u) {
                tmp[ff - 1u] = 0xFFu;
                --ff;
            }
        }
    }

    for (i = 0u; i < ti; ++i)
        buf[i] = tmp[i];
    *icon_col = DETAIL_ICON_COL_OFF;
}
