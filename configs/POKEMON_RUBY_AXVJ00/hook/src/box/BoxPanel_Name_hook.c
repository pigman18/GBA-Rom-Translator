/* =============================================================================
 * src/box/BoxPanel_Name_hook.c — PC 盒子信息面板：行0 昵称 + 清残留格
 * -----------------------------------------------------------------------------
 * 1) 行0 昵称：MonName_ForDisplay(species, nickname)（未改名→中文，改名→原名）。
 *    蛋（构建器 0x08098CBC 判 [0x02000C29] 非 0 的分支）昵称固定是「タマゴ」，
 *    这里直接写「蛋」= F7 00 02 EE，并把等级尾巴一起丢掉。
 * 2) 清残留：构建器/打印器都只写字不清格，12px 字模空白区又是 nibble 0（透明），
 *    所以换宠后旧字块会留在屏上、透明处会透出后层黄底。
 *    刷新入口先把面板三行（ty 11..16, tx 0..8）写回原版空白 tile：
 *    奇数 tile 行 0x1001、偶数 0x1002（origin 同格实测值）。
 *    不重排、不切字号、不碰 PrintNextChar。
 * ============================================================================= */
typedef unsigned char u8;
typedef unsigned short u16;

#define PANEL_ROW0 ((u8 *)0x02000C35u)
#define PANEL_NICK ((const u8 *)0x02000C2Au)
#define PANEL_SPECIES (*(volatile u16 *)0x02000C20u)
#define PANEL_IS_EGG (*(volatile u8 *)0x02000C29u)
#define ROW_LEN 36

#define BG0_MAP ((volatile u16 *)0x0600F800u)
#define BLANK_ODD 0x1001u
#define BLANK_EVEN 0x1002u

extern const u8 *MonName_ForDisplay(u16 species, const u8 *nickname);
extern void BoxPanel_Row4_Clear(void);   /* 第四行缓冲（见文件末 第 10 节配套） */
extern void BoxPanel_Row4_Build(void);

static void clear_panel_cells(void)
{
    int ty, tx;
    /* T6 整组左移一格（0x08094D70 left=0）后文本从 tx0 起，所以必须连 tx0 一起清：
       否则「整行空白」的行（实测：蛋的行1）没人写 tx0，上一只的 '/' 字模会留在 map 里。 */
    for (ty = 11; ty <= 16; ty++) {
        u16 tile = (ty & 1) ? BLANK_ODD : BLANK_EVEN;
        for (tx = 0; tx <= 8; tx++)
            BG0_MAP[ty * 32 + tx] = tile;
    }
    /* 第 3 行（道具）新占 ty 17/18；这两行原版底纹是 0x12A8，不是文本行的 1001/1002 */
    for (ty = 17; ty <= 18; ty++)
        for (tx = 1; tx <= 8; tx++)
            BG0_MAP[ty * 32 + tx] = 0x12A8u;
}

static void write_egg_name(void)
{
    u8 *row = PANEL_ROW0;
    row[0] = 0xF7u;
    row[1] = 0x00u;
    row[2] = 0x02u;
    row[3] = 0xEEu;   /* charmap 02EE = 蛋 */
    row[4] = 0xFFu;
    for (int i = 5; i < ROW_LEN; i++)
        row[i] = 0xFFu;
}

void BoxPanel_Name_C(void)
{
    u8 *row = PANEL_ROW0;
    const u8 *disp;
    u8 tmp[ROW_LEN];
    int i, e = -1, t = -1, p = 0;

    clear_panel_cells();
    BoxPanel_Row4_Clear();   /* 蛋/空槽时构建器不会写第四行，先抹成空 */

    if (PANEL_IS_EGG) {   /* 蛋：只显示「蛋」，行1/2 由构建器清空 */
        write_egg_name();
        return;
    }

    for (i = 0; i < ROW_LEN; i++) {
        if (row[i] == 0xFFu) {
            e = i;
            break;
        }
    }
    if (e < 0)
        return;

    disp = MonName_ForDisplay(PANEL_SPECIES, PANEL_NICK);
    if (!disp)
        return;

    /* 第四行文本不在这里写：行1 尚未构建，性别尾巴还没有。
       文本由绘制桩 BoxPanel_Row4_Buf 在 r4==2 那一趟现组（见文件末）。 */

    /* 尾巴起点 = 名字后的第一个 0x00（原版是「空格 + 等级数字 + FF」） */
    for (i = 0; i < e; i++) {
        if (row[i] == 0x00u) {
            t = i;
            break;
        }
    }

    while (disp[p] != 0xFFu && p < ROW_LEN - 6)
        tmp[p] = disp[p], p++;

    if (t >= 0) {
        for (i = t; i <= e && p < ROW_LEN - 1; i++)
            tmp[p++] = row[i];
    }
    if (p == 0 || tmp[p - 1] != 0xFFu)
        tmp[p++] = 0xFFu;
    while (p < ROW_LEN)
        tmp[p++] = 0xFFu;

    for (i = 0; i < ROW_LEN; i++)
        row[i] = tmp[i];
}

/* =============================================================================
 * 第 10 节配套：第四行「性别 + Lv」
 * -----------------------------------------------------------------------------
 * 缓冲：自用一块 24B scratch —— 0x02000C59（行1）尾部只剩 11B（0xC72..0xC7C），
 *   而「FC 05 pal ♂ + FC 05 0F + Lv + 3 位数字 + FF」最长 13B，放不下；0x02001CB8
 *   在 ROM 里被 4 处 dword 引用、0xCA1 是精灵句柄区，都不能用。
 *   0x0203E000 是渲染器 GRID_DIAG 的环形日志区（docs §9.4.4 实证恒零、不被堆使用），
 *   产品构建不启用 diag，整块空置，故借用其头部 24B。
 * 构建时机：绘制桩 BoxPanel_Row4_Buf（行号 r4==2 那一趟），此时行1 已由 0x08094C90 建好。
 * 性别从行1 尾巴捡，不调 ROM 函数：原版构建器在 FF 之后写「05 pp 符号」，
 *   ♂ = 05 0B B5 / ♀ = 05 0C B6 / 无性别 = 01 00（尼多兰两系强制无性别）。
 * 等级 = [0x02000C28]。
 * 文本口径：「性别符号 + Lv + 数字」，如 ♂Lv36 / ♀Lv100；无性别只出 Lv。
 * 性别符号沿用原版转义 FC 05 <pal> ♂（FC = 引导符，05 = FC_PALETTE）；
 *   印完必须再 FC 05 01 复位（0x01 = 面板模板默认，白字+透明底），
 *   否则后面的 Lv 数字会跟着符号色整行变青。
 * ============================================================================= */
#define ROW4_BUF ((u8 *)0x0203E000u)   /* 独立 scratch（diag 区，产品构建空置；自带 24B 够长） */
#define ROW4_LEN 24
#define LINE1_BUF ((const u8 *)0x02000C59u)
#define LINE1_LEN 36
#define PANEL_LEVEL (*(volatile u8 *)0x02000C28u)
#define ROW4_PAL_DEFAULT 0x01u       /* 模板 id24 的 byte4 = 0x08 08xxx... 实测 0x01：行0-2 的白字/透明底就靠它 */

void BoxPanel_Row4_Clear(void)
{
    int i;
    u8 *r = ROW4_BUF;
    for (i = 0; i < ROW4_LEN; i++)
        r[i] = 0xFFu;
}

void BoxPanel_Row4_Build(void)
{
    u8 *r = ROW4_BUF;
    u8 lv = PANEL_LEVEL;
    int p = 0, i;

    if (!PANEL_IS_EGG && PANEL_SPECIES != 0u) {
        /* 行1：找结束符，后面紧跟 05 <pal> <符号> 才算有性别 */
        for (i = 0; i + 3 < LINE1_LEN; i++) {
            if (LINE1_BUF[i] == 0xFFu) {
                if (LINE1_BUF[i + 1] == 0x05u && (LINE1_BUF[i + 3] == 0xB5u || LINE1_BUF[i + 3] == 0xB6u)) {
                    r[p++] = 0xFCu;   /* FC = 转义引导；05 = FC_PALETTE，下一字节是调色板号 */
                    r[p++] = 0x05u;
                    r[p++] = LINE1_BUF[i + 2];
                    r[p++] = LINE1_BUF[i + 3];
                    r[p++] = 0x00u;   /* 半角空格：火红是「♂ Lv100」，符号与 Lv 之间留 8px */
                    r[p++] = 0xFCu;   /* 符号印完复位成默认调色板，否则 Lv 数字会跟着变成符号色 */
                    r[p++] = 0x05u;
                    r[p++] = ROW4_PAL_DEFAULT;
                }
                break;
            }
        }

        r[p++] = 0xC6u;   /* L */
        r[p++] = 0xEAu;   /* v */

        if (lv >= 100) {               /* 等级上限 100，只可能刚好 100 */
            r[p++] = 0xA2u; r[p++] = 0xA1u; r[p++] = 0xA1u;
        } else if (lv >= 10) {
            u8 t = lv;
            int q = 0;
            while (t >= 10) { t = (u8)(t - 10u); q++; }   /* 不用除法：裸机链接无 __aeabi_uidiv */
            r[p++] = (u8)(0xA1u + q);
            r[p++] = (u8)(0xA1u + t);
        } else {
            r[p++] = (u8)(0xA1u + lv);
        }
    }

    for (i = p; i < ROW4_LEN; i++)
        r[i] = 0xFFu;
}


