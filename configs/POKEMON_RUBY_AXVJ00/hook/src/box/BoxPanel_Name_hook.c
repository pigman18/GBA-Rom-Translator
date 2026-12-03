/* =============================================================================
 * src/box/BoxPanel_Name_hook.c — PC 盒子信息面板：行0 昵称 + 清残留格
 * -----------------------------------------------------------------------------
 * 1) 行0 昵称：MonName_ForDisplay(species, nickname)（未改名→中文，改名→原名）。
 *    蛋（构建器 0x08098CBC 判 [0x02000C29] 非 0 的分支）昵称固定是「タマゴ」，
 *    这里直接写「蛋」= F7 00 02 EE，并把等级尾巴一起丢掉。
 * 2) 清残留：构建器/打印器都只写字不清格，12px 字模空白区又是 nibble 0（透明），
 *    所以换宠后旧字块会留在屏上、透明处会透出后层黄底。
 *    刷新入口先把面板三行（ty 11..16, tx 1..8）写回原版空白 tile：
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

static void clear_panel_cells(void)
{
    int ty, tx;
    for (ty = 11; ty <= 16; ty++) {
        u16 tile = (ty & 1) ? BLANK_ODD : BLANK_EVEN;
        for (tx = 1; tx <= 8; tx++)
            BG0_MAP[ty * 32 + tx] = tile;
    }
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
