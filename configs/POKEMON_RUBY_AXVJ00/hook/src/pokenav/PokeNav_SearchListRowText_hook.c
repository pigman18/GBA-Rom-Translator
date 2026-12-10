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
 *       3 字 = 36px，补一个 12px 空白字模；
 *       2 字 = 24px，补两个 12px 空白字模。
 *     空白字模编码 F7 00 01 F8：gidx = lead_adjust(0x01)*256 + 0xF8 = 248，
 *     字库第 248 槽实测 128B 全 0，引擎会把它当真实空白字形绘制——该格
 *     字模被刷成背景色并写入 tilemap 表项，名字变短时不再残留上一轮的字。
 *     （2026-12-10 实测：名字变长→变短的滚动行，旧字全部消失。）
 *     然后跳过原来的 1 字节分隔空格，直接接 FC05 性别/等级尾巴。
 *   这样性别回到 col20、`/` 到 col21、固定面板 tile 在 col22（原版的空格位）、
 *   等级到 col23，与日文 5 字行的几何一致。
 *
 * 空白字模 248 槽已扫描：字库 128B 全 0，且产物 ROM 中 F7 00 00 F8 零引用。
 *
 * ---------------------------------------------------------------------------------
 * 注入式落址（2026-12-10，BUG-49）
 *
 * 本界面行距 16px（2 个 tile 行）：行打印在 tile 行 top = 0,2,4,…，
 * 行序号 r = top>>1，最多 16 行（32x32 tilemap 的 32 个 tile 行）。
 * 引擎 tm1 网格按 (行号>>1)&7 只分 8 段，第 9 行起回绕到第 1 行那一段：
 * 不同行的字模写进同一个 tile，后写的覆盖先写的（实测共用 tile 4 对：
 * 043/044、081/082、0BF/0C0、0FD/0FE，即某行名字第 2 列与后面某行第 3 列）。
 * 表现为 3 字名+♂ 的行第 2 个字残缺、等级区多出粉色「1」。
 *
 * 这里只给本入口指定「每一行用哪块 tile」，落址由引擎的注入式落址完成
 * （text_tile.c TextTile_InjectBegin/End），引擎不认识本窗口。
 *
 * 专属池的依据（实测，run
 * _probe_nav_search_menu/20261210T130450_617406，origin 侧，查找全流程
 * 67 帧有 dump）：charBase 0 的 4bpp BG 在 0x200 以上只引用
 * 0x280-0x2FC、0x311、0x31F、0x381、0x388、0x3F1、0x3F8、0x3FF；
 * 下面三段在全流程中始终未被引用，且都不在任何 BG 的 tilemap 区
 * （本屏 BG map 在 VRAM 0xD800/0xE800/0xF000/0xF800，charBase 0 的
 * tile 0x000-0x3FF 只对应 VRAM 0x0000-0x7FFF）：
 *   段 A  0x200..0x27F（128 个）   行 0..7
 *   段 B  0x320..0x37F（96 个）    行 8..13
 *   段 C  0x390..0x3AF（32 个，在未引用段 0x389..0x3F0 内）   行 14..15
 *   共用  0x2FD..0x2FE（在未引用段 0x2FD..0x310 内）           各行相同的斜杠
 * 列表滚动期间游戏自己只改写 VRAM 0xF000..0xF7FF（BG3 的 tilemap），
 * 不碰图块区；进入详情页时游戏重载图块区。
 *
 * 未覆盖：进入动画的连拍帧没有 dump；美丽/聪明/可爱三种排序与其它存档未采集。
 */
#include "game.h"
#include "text_tile.h"

#define ROW_BUF_LIMIT 64u
#define NAME_FIELD_PX 48u
/* 空白字模 F7 00 01 F8：协议 F7 00 hi lo，hi=0x01 → gidx = 0*256 + 0xF8 = 248。
 * 字库第 248 槽实测 128B 全 0，绘制结果为纯背景色（真正清掉该格旧字）。
 * 注意 hi 是第 3 字节（BLANK_GLYPH_2）；第 2 字节必须保持 0x00，否则引擎
 * 不走 F7 分支，会把 4 字节拆成 4 个单字节字符（实测错位 5 格）。 */
#define BLANK_GLYPH_0 0xF7u
#define BLANK_GLYPH_1 0x00u
#define BLANK_GLYPH_2 0x01u
#define BLANK_GLYPH_3 0xF8u

/* 本界面专属池与行布局：由界面 hook 指定，引擎不内置。 */
#define SL_ROWS_MAX     16u      /* 32 个 tile 行 / 每行 2 个 */
#define SL_ROW_TILES    16u      /* 每行 8 个 tile 对（上片+下片） */
#define SL_SEG_A        0x200u   /* 行 0..7   */
#define SL_SEG_B        0x320u   /* 行 8..13  */
#define SL_SEG_C        0x390u   /* 行 14..15 */
#define SL_SEG_A_ROWS   8u
#define SL_SEG_B_ROWS   6u
#define SL_SHARED_BASE  0x2FDu   /* 各行相同的斜杠 */
#define SL_COL0         14u      /* 名字首列（行首空格占 left=13，不画字模） */
/* tx14..19 名字 + tx20 性别 + tx23 等级：各行内容不同，按行分配。
 * tx21 斜杠各行相同，共用。tx22 是游戏自己的固定面板格，不分配。 */
#define SL_ROW_MASK     0x027Fu  /* bit0..6 = tx14..20（名字 6 列 + 性别），bit9 = tx23（等级） */
#define SL_SHARED_MASK  0x0080u  /* bit7 = tx21 */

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

/* 每行的 tile 对起始地址（上片 t / 下片 t+1）。索引 = 行序号 0..15。 */
static const uint16_t sRowBase[SL_ROWS_MAX] = {
    SL_SEG_A + 0u * SL_ROW_TILES,  SL_SEG_A + 1u * SL_ROW_TILES,
    SL_SEG_A + 2u * SL_ROW_TILES,  SL_SEG_A + 3u * SL_ROW_TILES,
    SL_SEG_A + 4u * SL_ROW_TILES,  SL_SEG_A + 5u * SL_ROW_TILES,
    SL_SEG_A + 6u * SL_ROW_TILES,  SL_SEG_A + 7u * SL_ROW_TILES,
    SL_SEG_B + 0u * SL_ROW_TILES,  SL_SEG_B + 1u * SL_ROW_TILES,
    SL_SEG_B + 2u * SL_ROW_TILES,  SL_SEG_B + 3u * SL_ROW_TILES,
    SL_SEG_B + 4u * SL_ROW_TILES,  SL_SEG_B + 5u * SL_ROW_TILES,
    SL_SEG_C + 0u * SL_ROW_TILES,  SL_SEG_C + 1u * SL_ROW_TILES,
};

/* 按本行的 top 开启注入式落址。
 * 列表行函数 0x080EBCB4(arg1=top) 的调用者（0x080EBC1C）从结构字段取首行的 top，
 * 每画一行 top += 2；实测各行打印在 tile 行 0,2,4,…，所以行序号 = top>>1。
 *
 * 只对「以 F7 中文名开头的行」开启：上面的补位逻辑只把中文名补到固定 48px，
 * 性别、斜杠、等级才落在固定的 tx20/tx21/tx23。英文/日文昵称的行不补位，
 * 性别与斜杠的位置随名字长度变化（实测有的行性别在 tx21，有的行斜杠在 tx21），
 * 共用斜杠的 tile 会被它们互相覆盖（2026-12-10：nav_full 英文昵称行斜杠消失）。
 * 这些行不开启注入，保持引擎默认落址，与改动前完全一致。
 * top 为奇数或超出 16 行时也不开启。 */
void PokeNav_SearchListRowText_Inject(unsigned top, const uint8_t *buf)
{
    unsigned row;

    top &= 0xFFu;              /* 原版 0x080EBCEA：打印用 top = r6 & 0xFF */
    if (!buf || buf[0] != 0x00u || buf[1] != 0xF7u || buf[2] != 0x00u)
        return;                /* 不是「行首空格 + F7 中文名」的行 */
    row = top >> 1;
    if ((top & 1u) != 0u || row >= SL_ROWS_MAX)
        return;
    TextTile_InjectBegin(SL_COL0, SL_ROW_MASK, sRowBase[row],
                         SL_SHARED_MASK, SL_SHARED_BASE);
}
