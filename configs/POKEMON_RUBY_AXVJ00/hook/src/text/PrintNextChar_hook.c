/* =====================================================================================
 * PrintNextChar_hook.c — AXVJ 12px 渲染器：纯函数 tile 网格（运行时唯一 C 模块）
 *
 * ── 为什么重写（2026-11-11 晚）────────────────────────────────────────
 * 串页方案把「12px 相位」整体前移到构建期，于是每列 64B 内容必须在运行时
 * 搬进某个 VRAM tile —— 反推出 PHYS 池 / 288 对槽 / 4.4MB 页表，
 * 也就是又回到了「管 tile」；而池子盖住原版场景图块，画面出现黑块碎片。
 *
 * 本文件回到 11-10 已实证的机制（TASKS.md §1.2 / POKEMON_RUBY §9.3.3）：
 *   tile = TILE_BASE + (row&7)*62 + col*2   ← 屏幕行列的**纯函数**
 *   12px 跨列共享由**运行时逐像素合成**：读回该列 64B，清本字墨迹盒，
 *   写墨迹，再 32bit 写回。共享列的前 4px 落在盒外，天然不被邻字擦掉。
 * 没有分配器、没有水位、没有回收、没有场景门控、没有页表、没有 EWRAM 相位表。
 * 全部 tile 落在原版自己的 [TB, TB+0x1F0) 预载字库区内，不碰 UI 图标。
 *
 * 重印清尾：cbc5ce5 的 clear_cols 在网格引擎 + 开始菜单同 printer 同 seg 下会
 * 把光标重绘误判成重印，洗掉整行菜单字并误伤备忘第二行；暂不在此层清尾。
 *
 * ── 协议（用户口径）───────────────────────────────────────────────────
 * 全局统一 `F7 00 hi lo`。流里只有：
 *   F7 00 hi lo   4B / 12px   → 0x09000000 字库，gidx = lead_adjust(hi)*256+lo
 *   PCS 单字节    1B / 8px    → 0x36..0x3E 走 CHS Sym@0x091E0000（64B/字）；
 *                               其余走原版 GetGlyphTilePointers 现场展开
 *   FA..FF 控制码             → 原版状态机
 *
 * ── hook 链与 lr 契约 ─────────────────────────────────────────────────
 * P01 @0x080032F8 → entry.s EngineEntry（bx）→ PrintNextChar_Hook（本文件唯一导出）。
 * P01 只盖 8B 且订址桩用 bx（非 bl），C 的 lr = 原版调用者返回地址；
 * 从 C 再 bl PrintNextChar_Origin 会多压一层 {r4,lr} → 栈失衡，
 * 故任何情况下都不回落原版 PrintNextChar（设计 §5.1 判断 D）。
 * ===================================================================================== */
#include "game.h"
#include "text_grid.h"

/* =====================================================================
 * §0 可选运行时诊断（-DGRID_DIAG 才启用；产品构建不带）
 *
 * 环形日志落 0x0203E000（docs §9.4.4 实证该区恒零、不被堆使用），
 * 128 条 × 24B；写指针在 +0x1000。bot 的 shot 会落 ram.bin，
 * 离线按 EWRAM 偏移 0x3E000 解码即可，无需 GDB。
 *
 * 24B/条：[0]tag [1..2]code [3]phase [4]cx [5]rel [6]col [7]flags
 *         [8..9]t0 [10]fg_used [11]bg_used
 *         [12]winC [13]winD [14]winE [15]palette
 *         [16]tpl5 [17]tpl6 [18]tpl7 [19]tpl8
 *         [20..23]textPtr
 * ===================================================================== */
typedef struct GridTarget GridTarget;   /* 定义见 §3，§0 的前置声明只需不完整类型 */
#ifdef GRID_DIAG
#define DIAG_BASE   0x0203E000u
#define DIAG_RECS   128u
#define DIAG_RECB   24u
#define DIAG_SEQP   0x1000u
/* ★ 2026-11-26：p0/p1 原样快照区（排查 x8 列丢失用）。
 *   放在 0x0203F100 —— 不能放 0x0203E200！
 *   实测（battle_scent 044 帧 ram.bin）：0x3E200 起被游戏的图形数据占用
 *   （首字节 cd 06 00 02 ff ff...），写进去会被覆盖、seq 恒为 0。
 *   旧 diag 区 0x3E000..0x3EC00 + seq@0x1000 之后，0x1100 起实测全零，
 *   故用 0x3F100。
 *
 *   布局：16 条环形，每条 136B = [0..1]gidx [2]phase [3]ncols
 *                              [4..67] p0 64B  [68..131] p1 64B
 *   写指针在 +0x1F00。 */
#define DIAG_P1BASE 0x0203F100u
#define DIAG_P1RECS 16u
#define DIAG_P1RECB 136u
/* ⚠ 2026-11-26 修正：原来写 0x1F00 是错的 ——
 *   0x0203F100 + 0x1F00 = 0x02041000，已经越过 0x0203F980 的记录区末尾，
 *   落在别处被覆盖（实测读回来 seq 恒为 0x0A2D2B45 这种垃圾值）。
 *   记录区实际占 16*136 = 2176 = 0x880，故 seq 放 +0xA00 = 0x0203FB00。 */
#define DIAG_P1SEQP 0xA00u
static void diag_emit(unsigned tag, unsigned code, unsigned phase,
                      TextPrinter *win, const GridTarget *t, unsigned t0,
                      unsigned fg, unsigned bg);
static void diag_ctrl(unsigned tag, unsigned code, uint16_t index);
static void diag_store(unsigned t0, const uint8_t *p0);
static void diag_read(unsigned t0, uint32_t base, unsigned wpx,
                      unsigned phase, TextPrinter *win);
static void diag_pair(unsigned gidx, unsigned phase, unsigned ncols,
                      const uint8_t *p0, const uint8_t *p1);
#else
#define diag_emit(t,c,ph,w,gt,t0,fg,bg)          ((void)0)
#define diag_ctrl(t,c,i)                         ((void)0)
#define diag_store(t0,p0)                        ((void)0)
#define diag_read(t0,b,w,ph,win)                 ((void)0)
#define diag_pair(gi,ph,nc,a,b)                  ((void)0)
#endif

/* =====================================================================
 * §1 原版语义常量
 * ===================================================================== */
enum {
    AXV_STATE_END = 0,
    AXV_STATE_BEGIN,
    AXV_STATE_NORMAL,
    AXV_STATE_CHAR_DELAY,
    AXV_STATE_PAUSE,
    AXV_STATE_WAIT_BUTTON,
    AXV_STATE_NEWLINE,
    AXV_STATE_PLACEHOLDER,
    AXV_STATE_WAIT_CLEAR,
    AXV_STATE_WAIT_SCROLL,
    AXV_STATE_WAIT_SOUND
};

#define FC_FG            1u
#define FC_BG            2u
#define FC_SHADOW        3u
#define FC_ALLCOLORS     4u
#define FC_PALETTE       5u
#define FC_FONT          6u
#define FC_DEFAULTFONT   7u
#define FC_PAUSE         8u
#define FC_WAITBUTTON    9u
#define FC_WAITSOUND     10u
#define FC_PLAYBGM       11u
#define FC_PLAYSE        12u
#define FC_ESCAPE        13u
#define FC_SHIFT_TILE_X  14u
#define FC_SHIFT_TILE_Y  15u
#define FC_CLEARWINDOW   16u

#define TPL_TILE_DATA    0x0C
#define TPL_TILEMAP      0x10
#define TPL_DEFAULT_FONT 0x08

/* =====================================================================
 * §2 纯函数网格：行 / 列 / tile 号
 * ===================================================================== */
/* GetCursorTilemapPointer@0x08003708 里 (curY+curTY) 本身就是 tilemap 行号
 * （每行 32 项）；换行 CTY += 2（16px 字占上下两行）⇒ >>1 是连续文本行号。 */
static unsigned grid_row(TextPrinter *win)
{
    return ((unsigned)win_u8(win, WIN_CURSOR_Y)
            + (unsigned)win_u8(win, WIN_CURSOR_TILE_Y)) >> 1;
}

/* 行段存储列（BUG-B 2026-11-19，2026-11-23 按 BUG-9 收敛）。
 *
 * 公式只有 8 个 band，而图鉴列表要画 11 行（GDB 实测 curY 10..30 ⇒
 * row 5..15）。row 13 的 row&7 = 5，与 row 5 同 band 同列 ⇒ 同 tile，
 * 第 9 行字模直接覆盖第 1 行：顶行「No003 妙蛙花」变「No011 ------」。
 * tilemap 实测 0x15F..0x16E 被 (r10/r11) 与 (r26/r27) 双重引用。
 *
 * 修法（BUG-B）：回绕行把**存储列**翻到另半区（col ^ 16）——屏幕位置由
 * tilemap 表项决定，与存储 tile 号无关，所以画面不变。
 *
 * BUG-9 修正：无条件翻会制造新碰撞。存档框实测
 *   信息框第 1 行 row0 col1..8  → tile 5,7,9..（不翻）
 *   确认句第 2 行 row8 col16..19 → 16^16 = 0 → tile 3,5,9
 * 两句同 band0，确认句后画，把「118」覆盖成「里吗？」的残字。
 * 现改成**只有该 tile 真被本列别的行引用时才翻**：
 *   · 图鉴 row13 col1 展开后正是 row5 指着的 tile → 照旧翻，11 行不撞
 *   · 存档框确认句 col16 展开后本列无人引用 → 不翻 → 与信息框错开
 * 判据只扫「同一列」32 项，与 grid_tile_taken 同口径（排除本格自身）。 */
static int grid_col_claims_tile(TextPrinter *win, unsigned row,
                                unsigned col, uint16_t t0);

/* band 只有 8 个，而 tilemap 有 32 行（16 个文本行）⇒ row 与 row+8 同 band。
 *
 * ★ 2026-12-02（BUG-23）实测 bot pc_storage 20261202T210113 帧 050 DIAG 记录，
 *   两窗同 tilemap：
 *     消息框 row8(cx=4) 先写 col4=0x00B col5=0x00D col7=0x011 col8=0x013
 *                        col10=0x017 col11=0x019
 *     PC 菜单 row0(cx=2) 后写 col5=0x00D col6=0x00F col8=0x013 col10=0x017
 *   同一对 tile 被两窗同时引用，菜单字模覆盖消息框 → 屏上「廿行通信呢?」。
 *   旧实现只让 row>=8 避让（row<8 直接 return col），于是「谁后打印谁覆盖」，
 *   与打印顺序绑死，加窗口白名单/坐标判据只会换一个受害者。
 *
 * 修法：所有行同一判据。本列 band 内的 tile 已被别的行引用 ⇒ 翻 col^16
 * 半区；翻完**再验一次**半区列是否也被引用（BUG-9 翻半区反撞就是漏了这步）。 */
static uint16_t grid_tile_of(TextPrinter *win, unsigned band, unsigned col)
{
    return (uint16_t)((unsigned)win_u16(win, WIN_TILE_BASE) + 2u
                      + band * GRID_SEG_TILES + 2u * col);
}

static unsigned grid_store_col(TextPrinter *win, unsigned row, unsigned col)
{
    unsigned band = row & (GRID_SEG_COUNT - 1u);

    if (!grid_col_claims_tile(win, row, col, grid_tile_of(win, band, col)))
        return col;
    /* 只翻低 4 位：保证结果仍在 [0, GRID_COLS_PER_SEG) 内 */
    if (!grid_col_claims_tile(win, row, col ^ 16u,
                              grid_tile_of(win, band, col ^ 16u)))
        return col ^ 16u;
    return col;
}

static uint16_t grid_tile(TextPrinter *win, unsigned col)
{
    uint16_t tb = win_u16(win, WIN_TILE_BASE);
    unsigned row = grid_row(win);

    /* textMode3：GetBlankTileNum = TB+1。若 arena 从 TB 起算，band0/col0
     * 的 lower 正好是 TB+1 → 写汉字/▶ 时踩碎「空白」模板；开始菜单
     * RedrawMenuCursor 再 Blank 把格指回 TB+1，屏上冒灰影残墨
     *（bot：START 开→关→开→上下，残墨色 (74,74,74)=阴影灰）。
     * 存储列由 grid_store_col 决定（含 BUG-9 的按需翻半区）。 */
    return (uint16_t)((unsigned)tb + 2u
            + (row & (GRID_SEG_COUNT - 1u)) * GRID_SEG_TILES
            + 2u * grid_store_col(win, row, col));
}

/* =====================================================================
 * textMode 0 直写（BUG-C，2026-11-19 GDB + 反汇编定案）
 *
 * **只有 textMode 1 需要分配 tile**（原版按字形槽号 tile=TB+2*glyph，
 * 所以预载 UI 图形与文本永不互踩）。其余 textMode 全是**直写**：
 *
 *   textMode 0 — 累加器  tile = TILE_BASE + TILE_OFFSET
 *   textMode 2 — 写 win+0x20 缓冲（grid_setup 的 buffered 分支）
 *   textMode 3 — 屏幕行列 tile = TB + 2 + (curX+curTX) + 30*(curY+curTY)
 *                （反汇编 0x080034E0 逐条确认：adds #2 / lsls#4+subs / lsls#1
 *                  = row*30；注意是 row*30 不是 band*62）
 *
 * GDB 实测 origin 侧（battle_menu_audit 20261119T171208，**未打补丁** ROM，
 * 在 PrintNextChar@0x080032F8 入口逐字采样 win）：
 *
 *   菜单窗 TB=0x190 curX=19：
 *     index  TILE_OFF  curTX  curTY
 *       0      0x00      0      0    ← 串首
 *      17      0x12      9      0
 *      18      0x12      0      2    ← 换行：TILE_OFF 不变，curTX 归零
 *      27      0x24      9      2
 *
 * ⇒ textMode 0 三铁律：
 *   ① tile = TILE_BASE + TILE_OFFSET
 *   ② 每印一个字 TILE_OFFSET += 2（行内恒有 TILE_OFFSET = 2*cursorTileX）
 *   ③ 换行时 TILE_OFFSET **不清零**，只有 curTX 归零、curTY += 2
 *   且**没有冲突规避、没有 0x1F0 上限**。
 *
 * 旧实现把 textMode 0 也套网格 TB+2+band*62+2*col：
 *   TB=0x1B8 row=17 → band=1 → 0x1F8 > 0x1F0 ⇒ 越界分支 return，
 *   整个战斗对话框一字不写（BUG-C 症状）；冲突规避还会把相邻两字
 *   迁到同一空闲 tile（实测 x20/x21 同指 0x1A4 → 「宝可梦」和「逃跑」
 *   之间冒残字）。
 * ===================================================================== */

/* textMode 0 的 tile 号 = TB + TILE_OFFSET（铁律 ①）。 */
static uint16_t grid_tile_linear(TextPrinter *win)
{
    return (uint16_t)((unsigned)win_u16(win, WIN_TILE_BASE)
                    + (unsigned)win_u16(win, WIN_TILE_OFFSET));
}

/* ---------------------------------------------------------------------
 * tile 冲突规避（2026-11-13 实测定案）
 *
 * 原版 tm1 按**字形槽号**分配（tile = TB + 2*glyph），所以预载的 UI 图形
 * 与文本永远不会互踩。本引擎按**屏幕位置**分配（row/col 纯函数），于是
 * 「窗口 charBase 里同时躺着别的图形」时必然撞车：
 *
 *   队伍菜单 row5 段 = 0x137..0x175；游戏把「麻痹」椭圆预载在 tile
 *   0x156..0x159（tilemap (5..8,6)，pal 11）。右侧列表第 4 格的昵称
 *   落在 col 16..19 → 正好是 0x157/0x159/0x15B/0x15D，把椭圆三个 tile
 *   改写成汉字笔画，实机表现为「黄竖条 + 红碎字、椭圆整段消失」。
 *
 * 判据（不是地址白名单）：写之前扫一遍**本窗口自己的 tilemap**，
 * 若目标 tile 已被「不属于本格」的格子引用 ⇒ 换一对没人引用的 tile
 * 承载，并把本格指向它。没有状态、没有分配器水位；只有「这一格现在
 * 能不能用」的即时判断，所以图形没了自然又回到纯函数 tile。
 * ------------------------------------------------------------------- */
/* 本窗字库基址（与 grid_setup 同一口径：tpl+0x0C 或 tm2 缓冲）。 */
static uint32_t grid_tile_base(TextPrinter *win)
{
    const uint8_t *tpl = win_template(win);

    if (win_u8(win, WIN_TEXTMODE) == 2u
        || (tpl != 0 && win_u32(tpl, TPL_TILEMAP) == 0u))
        return win_u32(win, WIN_TILE_DATA);
    return tpl ? *(const uint32_t *)(const void *)(tpl + TPL_TILE_DATA) : 0u;
}

/* ── BUG-32：字模 tile 不能落在任一启用 BG 的 tilemap 区（2026-12-05）──
 * 队伍界面 HP 窗口的字模 char base = 0x06004000，而 BG2 map base = 0x06007800
 * （BG2CNT=0x0F08），map 占 0x7800..0x7FFF，与 char base 的 tile 448..511
 * （0x1C0..0x1FF）**同一块 VRAM**。第 6 行 HP 斜杠按 band7/col25 落到
 * t0=0x1E7/0x1E8（0x7CE0/0x7D00），随后 grid_clear_msgbox_area 清 BG2
 * map 行时把 0x7D06/0x7D0A/0x7D14/0x7D1C 写成空白表项，正好改掉斜杠字模
 * 的几个像素 → 屏上 8 个红点（值 0x1002/0x0002，palette bank 1 + tile 2）。
 * 修法：分配/迁址时把与任何启用 BG 的 map 字节区间重叠的 tile 对判为不可用。
 * 只用 DISPCNT/BGxCNT 现读，不写死地址；map 大小按 CNT bit14-15 折叠。 */
static uint32_t grid_bg_map_start(unsigned bg)
{
    uint16_t cnt = *(volatile uint16_t *)(uintptr_t)(0x04000008u + 2u * bg);

    return 0x06000000u + (uint32_t)(((cnt >> 8) & 0x1Fu) * 0x800u);
}

static uint32_t grid_bg_map_bytes(unsigned bg)
{
    uint16_t cnt = *(volatile uint16_t *)(uintptr_t)(0x04000008u + 2u * bg);
    unsigned sz = (cnt >> 14) & 3u;

    return (sz == 0u) ? 0x800u : ((sz == 3u) ? 0x2000u : 0x1000u);
}

static int grid_tiles_overlap_bgmap(uint32_t base, unsigned n, unsigned ntiles)
{
    uint32_t a0 = base + 32u * n;
    uint32_t a1 = a0 + 32u * ntiles;
    uint16_t dispcnt = *(volatile uint16_t *)(uintptr_t)0x04000000u;
    unsigned bg;

    for (bg = 0u; bg < 4u; ++bg) {
        uint32_t m0, m1;

        if (!(dispcnt & (uint16_t)(1u << (8u + bg))))
            continue;
        m0 = grid_bg_map_start(bg);
        m1 = m0 + grid_bg_map_bytes(bg);
        if (a0 < m1 && m0 < a1)
            return 1;
    }
    return 0;
}

static uint16_t grid_tilemap_entry(const uint16_t *map, unsigned x, unsigned y)
{
    return (uint16_t)(map[y * GRID_TILEMAP_W + x] & 0x3FFu);
}

/* 只改低 10 位 tile 号，保留调色板/翻转等高位（与 grid_tilemap_entry 对称）。
 * BUG-11 清行尾用。 */
static void grid_tilemap_set(uint16_t *map, unsigned x, unsigned y,
                             uint16_t tile)
{
    uint16_t *p = &map[y * GRID_TILEMAP_W + x];
    *p = (uint16_t)((*p & 0xFC00u) | (tile & 0x3FFu));
}

/* 光标所在 tilemap 行（与 UpdateTilemap 同口径）。
 * 禁止用 (row&7)*2：row≥8 时会把「本格」误判到 y=0/1（背包图一带），
 * 规避/占用扫描与真实写点错位 → 底行/切页撞 UI。 */
static unsigned grid_cursor_ty(TextPrinter *win)
{
    return (unsigned)win_u8(win, WIN_CURSOR_Y)
         + (unsigned)win_u8(win, WIN_CURSOR_TILE_Y);
}

/* 本格自己的两个表项（上/下 tile 行）；这两项不算「别人在用」。 */
static int grid_cell_own(TextPrinter *win, unsigned col,
                         unsigned x, unsigned y)
{
    unsigned ty = grid_cursor_ty(win);

    if (x != col)
        return 0;
    return y == ty || y == ty + 1u;
}

/* 本列里除本格（上/下两行）之外，是否已有格子指向 t0（或 t0+1）。
 * 只扫**同一 band** 的行：tile 公式 `TB+2+band*62+2*col` 只依赖 band，
 * 不同 band 的行不可能指到同一 tile，把它们算进来是错的。
 *
 * ★ 2026-12-01 修「要做什么?」末字变乱码（换人界面）：
 *   旧实现扫全部 32 行（注释写的是「必然同 band」，代码却没过 band）。
 *   换人界面的菜单框装饰斜线落在 ty20（row=10 → band=2），指向 tile 0x11；
 *   而问号在 ty17（row=8 → band=0），它的本征 tile 也正是 0x11。
 *   旧代码据此判「0x11 已被占」→ grid_store_col 把 col 7 回绕成 23
 *   → t0 = 3+2*23 = 0x31，撞上 col=23 那个 12px 汉字的本征 0x31
 *   → 汉字（ncols>1 直接 return 本征，不做迁址）把问号字模覆盖掉，
 *     屏幕上 tx7 显示的是 tx23 那个字的碎片。
 *   tilemap 实测：ty17 tx7 = 0x031、ty17 tx23 = 0x031（同一对 tile）。
 *
 * 判据与 grid_tile_taken 同口径（排除本格自身）。 */
static int grid_col_claims_tile(TextPrinter *win, unsigned row,
                                unsigned col, uint16_t t0)
{
    const uint8_t *tpl = win_template(win);
    const uint16_t *map;
    unsigned y;
    unsigned band = row & (GRID_SEG_COUNT - 1u);

    if (!tpl || col >= GRID_TILEMAP_W)
        return 0;
    map = (const uint16_t *)(const void *)(uintptr_t)win_u32(tpl, TPL_TILEMAP);
    if (!map)
        return 0;
    for (y = 0u; y < GRID_TILEMAP_W; ++y) {
        unsigned v;
        /* 该行 tilemap 行号折算回 row，band 不同则不可能共用本 tile */
        if (((y >> 1) & (GRID_SEG_COUNT - 1u)) != band)
            continue;
        if (grid_cell_own(win, col, col, y))
            continue;
        v = grid_tilemap_entry(map, col, y);
        if (v == t0 || v == (unsigned)t0 + 1u)
            return 1;
    }
    return 0;
}

/* 收集本窗 tilemap 已被占用的 tile（排除本格自身）。返回 1 表示 t0/t0+1
   已被别人引用。 */
static int grid_tile_taken(TextPrinter *win, unsigned col,
                           uint16_t t0, uint32_t *used)
{
    const uint8_t *tpl = win_template(win);
    const uint16_t *map;
    unsigned x, y, i;

    for (i = 0u; i < GRID_TILE_BITS / 32u; ++i)
        used[i] = 0u;
    if (!tpl)
        return 0;
    map = (const uint16_t *)(const void *)(uintptr_t)win_u32(tpl, TPL_TILEMAP);
    if (!map)
        return 0;

    for (y = 0u; y < GRID_TILEMAP_W; ++y) {
        for (x = 0u; x < GRID_TILEMAP_W; ++x) {
            unsigned v;
            if (grid_cell_own(win, col, x, y))
                continue;
            v = grid_tilemap_entry(map, x, y);
            if (v < GRID_TILE_BITS)
                used[v >> 5] |= 1u << (v & 31u);
        }
    }
    if (t0 >= GRID_TILE_BITS)
        return 0;
    if (used[t0 >> 5] & (1u << (t0 & 31u)))
        return 1;
    if (t0 + 1u < GRID_TILE_BITS &&
        (used[(t0 + 1u) >> 5] & (1u << ((t0 + 1u) & 31u))))
        return 1;
    return 0;
}

static int grid_tile_free(const uint32_t *used, unsigned n)
{
    if (n + 1u >= GRID_TILE_LIMIT || n + 1u >= GRID_TILE_BITS)
        return 0;
    if (used[n >> 5] & (1u << (n & 31u)))
        return 0;
    if (used[(n + 1u) >> 5] & (1u << ((n + 1u) & 31u)))
        return 0;
    return 1;
}

/* 预载图形判定：VRAM 里这一对 tile 已经**有内容**，而本格 tilemap 还
 * 没指向它 ⇒ 它是游戏预载的图形（如麻痹椭圆的 0x15A..0x15E）。
 * 这些 tile 在 tilemap 里暂时没有引用项（图形是在文本之后才挂上去的），
 * 单靠「被引用」判不出来，必须看 VRAM 本体。
 *
 * 反例（2026-11-13 第一次修复只查 tilemap）：0x157/0x158/0x159 因为
 * 椭圆已挂表而被避开，但同段 0x15B/0x15D 还没挂表，被当成空闲拿走，
 * 结果椭圆右半仍是汉字碎笔画。 */
static int grid_tile_vram_blank(uint32_t base, unsigned n)
{
    const volatile uint32_t *p =
        (const volatile uint32_t *)(uintptr_t)(base + 32u * n);
    unsigned i;

    for (i = 0u; i < 8u; ++i) {
        if (p[i] != 0u)
            return 0;
    }
    return 1;
}

/* 本格 tilemap 的两个表项是否已经指向 n（说明这对 tile 就是本格上次
 * 写的，可以原地重用，不算「别人的」）。 */
static int grid_cell_points_to(TextPrinter *win, unsigned col, unsigned n)
{
    const uint8_t *tpl = win_template(win);
    const uint16_t *map;
    unsigned ty;

    if (!tpl)
        return 0;
    map = (const uint16_t *)(const void *)(uintptr_t)win_u32(tpl, TPL_TILEMAP);
    if (!map || col >= GRID_TILEMAP_W)
        return 0;
    ty = grid_cursor_ty(win);
    if (ty + 1u >= GRID_TILEMAP_W)
        return 0;
    if (grid_tilemap_entry(map, col, ty) != n)
        return 0;
    if (grid_tilemap_entry(map, col, ty + 1u) != n + 1u)
        return 0;
    return 1;
}

/* n 是否为**任一 band**里「别的列」的纯函数本征 tile。
 *
 * 图鉴：同 band 内编号（8px 规避）抢名字列本征 →「No00妙」。
 * 背包：只禁同 band 时，× 会迁到其它行 band 的本征槽；该行 12px 再按
 * 公式写回同一 tile → 数量位撞字（docs/research/BAG_LIST_TILE_COLLISION.md）。
 *
 * 公式区 [TB+2, TB+2+8*62) 内每个偶对都是某 (band,col) 的本征槽；
 * 8px 规避不得占用「非本格」的本征对。规避失败则回退本征（见 resolved 末尾）。 */
static int grid_tile_is_other_col_natural(TextPrinter *win, unsigned n,
                                          unsigned except_col)
{
    uint16_t tb = win_u16(win, WIN_TILE_BASE);
    unsigned arena = (unsigned)tb + 2u;
    unsigned off, band, rem, nat_col, cur_band;

    if (n < arena || (unsigned)n + 1u >= GRID_TILE_LIMIT)
        return 0;
    off = (unsigned)n - arena;
    if ((off & 1u) != 0u)
        return 0;
    if (off >= GRID_SEG_COUNT * GRID_SEG_TILES)
        return 0;
    /* 62 非整幂：用减代除，避免链入 __aeabi_uidiv */
    band = 0u;
    rem = off;
    while (rem >= GRID_SEG_TILES) {
        rem -= GRID_SEG_TILES;
        band++;
    }
    nat_col = rem >> 1;
    if (nat_col >= GRID_COLS_PER_SEG)
        return 0;
    cur_band = grid_row(win) & (GRID_SEG_COUNT - 1u);
    /* 本格本征的**存储**列（回绕行按需翻半区，见 grid_store_col） */
    if (band == cur_band
        && nat_col == grid_store_col(win, grid_row(win), except_col))
        return 0;                    /* 本格本征，允许 */
    return 1;
}

/* 在 used 位图里找一对空闲 tile（不抢其它列本征、优先 VRAM 空白）。
 * 找不到返回 0xFFFF。used 须已由 grid_tile_taken 填好。
 * 从 grid_tile_resolved 内联循环拆出，供 grid_emit 的对话分支复用
 * （训练家列表 12px 本征被占时迁址；2026-11-17 bd8540c 的一部分）。 */
static uint16_t grid_tile_find_free(TextPrinter *win, unsigned col,
                                    const uint32_t *used)
{
    unsigned n;
    uint32_t base = grid_tile_base(win);

    for (n = (unsigned)win_u16(win, WIN_TILE_BASE) + 2u; n < GRID_TILE_LIMIT;
         n += 2u) {
        if (!grid_tile_free(used, n))
            continue;
        if (grid_tiles_overlap_bgmap(base, n, 2u))
            continue;                    /* BUG-32：勿落进 BG map 区 */
        if (grid_tile_is_other_col_natural(win, n, col))
            continue;                    /* 勿抢其它 (band,col) 本征 tile */
        if (grid_cell_points_to(win, col, n))
            return (uint16_t)n;
        if (grid_tile_vram_blank(base, n))
            return (uint16_t)n;
    }
    return 0xFFFFu;
}

/* BUG-32 专用：本征 tile 落进 BG map 时，找一对**非本征**空 tile。
 *
 * 为什么不能用 grid_tile_find_free：它只扫 TB+2 起的偶偏移对（都是某个
 * (band,col) 的本征槽），而队伍 HP 窗口同一列 8 个 band 的本征槽已被
 * 6 行 HP 文字全部占用 ⇒ 返回 0xFFFF，斜杠只能留在与 BG2 map 重叠的
 * 0x1E7/0x1E8。这里改扫 TB+3 起的奇偏移对（公式区永远不用这些对），
 * 以「tilemap 未引用 + VRAM 全空 + 不与任何 BG map 重叠」为准，
 * 找到后由 grid_emit 把本格表项指过去，下一帧 grid_cell_points_to 会复用。 */
static uint16_t grid_tile_find_free_odd(TextPrinter *win, unsigned col,
                                        const uint32_t *used)
{
    uint32_t base = grid_tile_base(win);
    unsigned n;

    for (n = (unsigned)win_u16(win, WIN_TILE_BASE) + 3u;
         n + 1u < GRID_TILE_LIMIT; n += 2u) {
        if (!grid_tile_free(used, n))
            continue;
        if (grid_tiles_overlap_bgmap(base, n, 2u))
            continue;
        if (grid_cell_points_to(win, col, n))
            return (uint16_t)n;
        /* 奇偏移对跨两个原版字槽，两片都要空 */
        if (grid_tile_vram_blank(base, n) && grid_tile_vram_blank(base, n + 1u))
            return (uint16_t)n;
    }
    return 0xFFFFu;
}

/* 解析本字真正要写的 tile。ncols>1（12px 跨列、phase=4 共享列）不迁移：
   共享列左 4px 属于前一个字，换 tile 会把它丢掉。Small 字库步进 8px，
   phase 恒为 0，所以队伍/战斗等 Small 窗口全部走得到规避。 */
static uint16_t grid_tile_resolved(TextPrinter *win, unsigned col, unsigned ncols)
{
    uint32_t used[GRID_TILE_BITS / 32u];
    uint32_t base = grid_tile_base(win);
    uint16_t t0 = grid_tile(win, col);
    uint16_t alt;

    if (ncols != 1u || win_u8(win, WIN_TEXTMODE) == 2u)
        return t0;
    /* BUG-32：本征 tile 落在启用 BG 的 map 区时先迁址。map 写入会直接
     * 改掉字模字节，所以不能走下面的「本格旧 tile 可重用」。 */
    if (grid_tiles_overlap_bgmap(base, t0, 2u)) {
        (void)grid_tile_taken(win, col, t0, used);
        alt = grid_tile_find_free(win, col, used);
        if (alt != 0xFFFFu && !grid_tiles_overlap_bgmap(base, alt, 2u))
            return alt;
        alt = grid_tile_find_free_odd(win, col, used);
        if (alt != 0xFFFFu)
            return alt;
        return t0;                       /* 无安全空位：维持现状 */
    }
    if (grid_cell_points_to(win, col, t0))
        return t0;                       /* 本格自己的旧 tile，可重用 */
    if (!grid_tile_taken(win, col, t0, used) &&
        grid_tile_vram_blank(base, t0))
        return t0;
    alt = grid_tile_find_free(win, col, used);
    return (alt != 0xFFFFu) ? alt : t0;   /* 整段都满：退回纯函数 tile */
}

/* 12px 相位：从串首（或最近换行 / 清窗口）到 index 累计像素，取低 3 位。
 * 零 EWRAM 状态 —— 原版 tm0 用 TILE_OFFSET 累加器，这里连累加器都不要。
 * FC 参数必须按类型跳过，否则颜色/字体号字节会被误当成 PCS 或 F7 前缀。 */
static unsigned fc_arg_count(uint8_t type)
{
    switch (type) {
    case FC_FG:
    case FC_BG:
    case FC_SHADOW:
    case FC_PALETTE:
    case FC_FONT:
    case FC_PAUSE:
    case FC_SHIFT_TILE_X:
    case FC_SHIFT_TILE_Y:
        return 1u;
    case FC_ALLCOLORS:
        return 3u;
    case FC_PLAYBGM:
    case FC_PLAYSE:
        return 2u;
    case FC_CLEARWINDOW:
        /* 实测 AXVJ：FC 0x10 带 2 字节参数（如逃跑消息 FC 10 11 00 うまく…），
         * 原误当「清窗口/0 参数」，只吃 FC 10 留下 11 00 → 渲染成杂字「5 」。
         * origin 引擎吃满 4 字节故干净。这里按 2 参数跳过。 */
        return 2u;
    case 0x11u:
    case 0x12u:
    case 0x13u:
    case 0x14u:
        /* 原版 EXT_CTRL_CODE_*：1 个参数字节。
         * 血条名字串末尾的 FC 13 37（ALIGN）就在这里；以前 default 返回 0，
         * 会把参数 0x37 当普通字形画出来。 */
        return 1u;
    case 0x15u:
    case 0x16u:
        return 0u;
    default:
        return 0u;   /* FC_ESCAPE 的被转义字节留给下一轮当普通 token 计宽 */
    }
}

static unsigned grid_width_adv(const uint8_t *text, uint16_t index, unsigned adv,
                               unsigned *tokens_out)
{
    unsigned w = 0u;
    unsigned tokens = 0u;   /* 已画过的 glyph 数（汉字 + PCS），对应原版 +64 的次数 */
    uint16_t i = 0u;

    if (!text) {
        if (tokens_out)
            *tokens_out = 0u;
        return 0u;
    }
    while (i < index) {
        uint8_t c = text[i];
        if (c == 0xFFu)
            break;
        if (c == 0xFEu || c == 0xFBu) {       /* 换行 / 等待清屏：相位归零 */
            w = 0u;
            tokens = 0u;                     /* 换行后新行从单元 0 重新数 */
            ++i;
            continue;
        }
        if (c == 0xFCu) {
            uint8_t type = (i + 1u < index) ? text[i + 1u] : 0u;
            i = (uint16_t)(i + 2u + fc_arg_count(type));
            continue;
        }
        if (c == 0xF7u && i + 1u < index && text[i + 1u] == 0u) {
            w += adv;
            ++tokens;
            i = (uint16_t)(i + 4u);
            continue;
        }
        if (c >= PCS_CTRL_BASE) {              /* FA / FD 等控制码：0px */
            ++i;
            continue;
        }
        w += CHS_GLYPH_ADVANCE_JP_PX;
        ++tokens;
        ++i;
    }
    if (tokens_out)
        *tokens_out = tokens;
    return w;
}

static unsigned grid_phase_adv(const uint8_t *text, uint16_t index, unsigned adv)
{
    return grid_width_adv(text, index, adv, 0) & 7u;
}

/* 当前文本自己的最大右边界（tilemap 列）。
 *
 * BUG-38：背包页的列表和底部说明共用同一个 window/tilemap；说明文字
 * 在 0xFE 换行时，旧 grid_clear_row_tail 固定清到 32 列，会把右侧列表
 * 的 tilemap 表项一起清成空白。这里按文本自身的行宽求右边界，清尾只
 * 清本文本的范围，不碰同一行上的其它窗口/其它文本。
 *
 * 行宽口径与 grid_width_adv 一致：F7=adv、PCS=8px、控制码=0px；
 * 0xFE/0xFB 换行，0xFC 跳过参数，0xFF 结束。 */
static unsigned grid_text_right(TextPrinter *win, const uint8_t *text,
                                unsigned adv)
{
    unsigned cx = win_u8(win, WIN_CURSOR_X);
    unsigned line_w = 0u;
    unsigned max = 0u;
    unsigned i = 0u;

    if (!text)
        return GRID_TILEMAP_W;

    while (i < 4096u) {
        uint8_t c = text[i];

        if (c == 0xFFu)
            break;
        if (c == 0xFEu || c == 0xFBu) {
            unsigned r = cx + ((line_w + 7u) >> 3);

            if (r > max)
                max = r;
            line_w = 0u;
            ++i;
            continue;
        }
        if (c == 0xFCu) {
            uint8_t type = (i + 1u < 4096u) ? text[i + 1u] : 0u;

            i += 2u + fc_arg_count(type);
            continue;
        }
        if (c == 0xF7u && i + 1u < 4096u && text[i + 1u] == 0u) {
            line_w += adv;
            i += 4u;
            continue;
        }
        if (c >= PCS_CTRL_BASE) {
            ++i;
            continue;
        }
        line_w += CHS_GLYPH_ADVANCE_JP_PX;
        ++i;
    }

    {
        unsigned r = cx + ((line_w + 7u) >> 3);

        if (r > max)
            max = r;
    }
    if (max > GRID_TILEMAP_W)
        max = GRID_TILEMAP_W;
    return max;
}

/* 按窗口字体号选宽度算相位（Small 窗必须用 8，否则整行错位）。
 *
 * ⚠ 这里的分支必须与下方 grid_font_select() 的 advance 选择保持一致。
 *   本函数定义在 grid_font_select 之前，无法调用它，所以两处是并列实现。
 *   Small=8 / Normal=12，改任一处都要同步另一处，否则相位与步进错配。
 */
static unsigned grid_phase_for(TextPrinter *win, const uint8_t *text, uint16_t index)
{
    uint8_t fn = win_u8(win, WIN_FONTNUM_REAL);
    return grid_phase_adv(text, index,
                          (fn == 2u || fn == 4u) ? CHS_GLYPH_ADVANCE_SMALL
                                                 : CHS_GLYPH_ADVANCE_PX);
}

/* GBA VRAM 禁止 byte 写：一列 64B 一律 32bit 读写。 */
static void grid_pair_load(uint8_t *p, uint32_t addr)
{
    uint32_t *d = (uint32_t *)(void *)p;
    const uint32_t *s = (const uint32_t *)(const void *)(uintptr_t)addr;
    unsigned i;
    for (i = 0u; i < GRID_PAIR_BYTES / 4u; ++i)
        d[i] = s[i];
}

static void grid_pair_store(const uint8_t *p, uint32_t addr)
{
    uint32_t *d = (uint32_t *)(void *)(uintptr_t)addr;
    const uint32_t *s = (const uint32_t *)(const void *)p;
    unsigned i;
    for (i = 0u; i < GRID_PAIR_BYTES / 4u; ++i)
        d[i] = s[i];
}

/* ★ 2026-12-02 BUG-23（A 方案）：tm3 的 8px×16px 列片在 VRAM 里不是连续
 * 64B —— 上半片(行0..7)在 tile t，下半片(行8..15)在 tile t+30。
 * 依据：反汇编 0x080034A8，第二个 tile 号用 (curY+curTY)+1 再乘 30。
 * 所以拆成两个 32B 片分别读写；GRID_PAIR_BYTES 仍是 64B 的**内存**布局。 */
static void grid_half_load(uint8_t *p, uint32_t addr)
{
    uint32_t *d = (uint32_t *)(void *)p;
    const uint32_t *s = (const uint32_t *)(const void *)(uintptr_t)addr;
    unsigned i;
    for (i = 0u; i < GRID_PAIR_BYTES / 8u; ++i)
        d[i] = s[i];
}

static void grid_half_store(const uint8_t *p, uint32_t addr)
{
    uint32_t *d = (uint32_t *)(void *)(uintptr_t)addr;
    const uint32_t *s = (const uint32_t *)(const void *)p;
    unsigned i;
    for (i = 0u; i < GRID_PAIR_BYTES / 8u; ++i)
        d[i] = s[i];
}

static void grid_tm3_load_col(uint8_t *p, uint32_t base, uint16_t t)
{
    grid_half_load(p, base + 32u * (uint32_t)t);
    grid_half_load(p + GRID_PAIR_BYTES / 2u,
                   base + 32u * (uint32_t)(t + GRID_TM3_ROW_STRIDE));
}

static void grid_tm3_store_col(const uint8_t *p, uint32_t base, uint16_t t)
{
    grid_half_store(p, base + 32u * (uint32_t)t);
    grid_half_store(p + GRID_PAIR_BYTES / 2u,
                    base + 32u * (uint32_t)(t + GRID_TM3_ROW_STRIDE));
}

/* 4bpp 低半字节 = 左像素（字库与 VRAM 同口径）。 */
static uint8_t grid_pair_px(const uint8_t *p, unsigned x, unsigned y)
{
    unsigned off = ((y >= 8u) ? 32u : 0u)
                 + (y & 7u) * 4u + ((x & 7u) >> 1);
    uint8_t b = p[off];
    return (x & 1u) ? (uint8_t)(b >> 4) : (uint8_t)(b & 0xFu);
}

static void grid_pair_set(uint8_t *p, unsigned x, unsigned y, uint8_t v)
{
    unsigned off = ((y >= 8u) ? 32u : 0u)
                 + (y & 7u) * 4u + ((x & 7u) >> 1);
    uint8_t b = p[off];
    if (x & 1u)
        p[off] = (uint8_t)((b & 0x0Fu) | (uint8_t)(v << 4));
    else
        p[off] = (uint8_t)((b & 0xF0u) | (uint8_t)(v & 0xFu));
}

/* 字库 128B = TL(0) BL(32) TR(64) BR(96)，16×16 槽。 */
static uint8_t grid_glyph_px(const uint8_t *g, unsigned x, unsigned y)
{
    unsigned tile = (x >> 3) * 2u + (y >> 3);
    unsigned off = tile * 32u + (y & 7u) * 4u + ((x & 7u) >> 1);
    uint8_t b = g[off];
    return (x & 1u) ? (uint8_t)(b >> 4) : (uint8_t)(b & 0xFu);
}

static void grid_copy32(uint8_t *dst, const uint8_t *src)
{
    uint32_t *d = (uint32_t *)(void *)dst;
    const uint32_t *s = (const uint32_t *)(const void *)src;
    unsigned i;
    for (i = 0u; i < 8u; ++i)
        d[i] = s[i];
}

/* =====================================================================
 * §3 目标格与发射
 * ===================================================================== */
struct GridTarget {
    uint32_t base;      /* VRAM 字库区基址（tpl+0x0C）或 tm2 缓冲（win+0x20） */
    unsigned cx;        /* 窗左缘列 curX */
    unsigned col;       /* 绝对列 = cx + cursorTileX */
    unsigned rel;       /* 初始 cursorTileX（tm2 缓冲按它线性排布） */
    int buffered;       /* 缓冲直绘：不写 tilemap */
};

static int grid_setup(TextPrinter *win, GridTarget *t)
{
    const uint8_t *tpl = win_template(win);

    t->cx  = win_u8(win, WIN_CURSOR_X);
    t->rel = win_u8(win, WIN_CURSOR_TILE_X);
    t->col = t->cx + t->rel;
    t->buffered = (win_u8(win, WIN_TEXTMODE) == 2u)
               || (tpl != 0 && win_u32(tpl, TPL_TILEMAP) == 0u);
    t->base = t->buffered ? win_u32(win, WIN_TILE_DATA)
                          : (tpl ? *(const uint32_t *)(const void *)(tpl + TPL_TILE_DATA) : 0u);
    return t->base != 0u && t->col < GRID_COLS_PER_SEG;
}

/* 与 grid_setup 的 buffered 判定同口径（textMode 2，或模板无 tilemap）。 */
static int grid_is_buffered(TextPrinter *win)
{
    const uint8_t *tpl = win_template(win);

    return (win_u8(win, WIN_TEXTMODE) == 2u)
        || (tpl != 0 && win_u32(tpl, TPL_TILEMAP) == 0u);
}

/* ★ BUG-39 V2：血条名字窗是否超过 6 格（48px）。
 *
 * 玩家血条名字区只有 6 格 = 48px；Small 汉字是 9px 墨迹 + 10px 步进，
 * 5 字名 + 8px 性别 = 58px，自然位置会落到第 7 格（主路径绕到左框）。
 * 这里只负责判断「10px 宽度 > 48px」；调用方把性别圆整到 cell6，
 * 再由主路径拷贝 hook 把 cell6 的 dn 片写到原 Lv 格 tile 0x048。
 *
 * 判据不按坐标，而是按：
 *   1) buffered（textMode 2）
 *   2) WIN_TILE_DATA 落在 eBattleInterfaceGfxBuffer 的名字区
 *   3) 串首是血条名字前缀 FC 02 02
 * 这样不会误伤队伍/摘要/菜单等同样用 fontNum=4 的 8px 文本。
 */
static int grid_healthbox_name_overflow(TextPrinter *win)
{
    uint32_t addr;
    const uint8_t *text;
    unsigned i, w, glyphs;

    if (!grid_is_buffered(win))
        return 0;
    addr = win_u32(win, WIN_TILE_DATA);
    if (addr < 0x02000520u || addr >= 0x02000B20u)
        return 0;
    text = (const uint8_t *)(uintptr_t)win_u32(win, WIN_TEXT_PTR);
    if (!text || text[0] != 0xFCu || text[1] != 0x02u || text[2] != 0x02u)
        return 0;

    /* 只统计名字 + 性别，最多 6 个字形；末尾 FC 13 37 不参与宽度。 */
    i = 0u;
    w = 0u;
    glyphs = 0u;
    while (i < 64u && text[i] != 0xFFu && glyphs < 6u) {
        uint8_t c = text[i];

        if (c == 0xFCu) {
            i += 2u + fc_arg_count((i + 1u < 64u) ? text[i + 1u] : 0u);
            continue;
        }
        if (c == 0xF7u && i + 1u < 64u && text[i + 1u] == 0u) {
            w += 10u;
            i += 4u;
            ++glyphs;
            continue;
        }
        if (c >= PCS_CTRL_BASE) {
            ++i;
            continue;
        }
        w += 8u;
        ++i;
        ++glyphs;
    }
    return w > 48u;
}

/* =====================================================================
 * textMode 3 线性落址（2026-12-02 BUG-23 / A 方案）
 *
 * 原版（反汇编 0x080034A8 实测）：
 *   tile = TB + 2 + (curX+curTX) + 30*(curY+curTY)
 *   同字下半片 = 上式用 (curY+curTY)+1 再算 ⇒ +30 tile
 * ⇒ 32 个 tilemap 行各自占 30 tile 段，行间天然不重叠。
 *
 * 旧实现把 32 行折叠成 8 个 band（TB+2+(row&7)*62+2*col），再用
 * grid_store_col 的 col^16 翻半区去避让 —— 折叠产生碰撞、避让只能换受害者。
 * 实测：tile 0x00B 同时被 row1 col4(菜单) 与 row17 col4(消息框) 引用。
 *
 * 本引擎 12px 步进，curTX 按 8px 单位已不连续，故用**行内已打印像素**
 * w_px 的 (w_px>>3) 代替 curTX；phase = w_px & 7。
 * ===================================================================== */
static int grid_is_tm3(TextPrinter *win)
{
    return win_u8(win, WIN_TEXTMODE) == 3u && !grid_is_buffered(win);
}

static uint16_t grid_tile_tm3(TextPrinter *win, unsigned wpx)
{
    unsigned row_raw = (unsigned)win_u8(win, WIN_CURSOR_Y)
                     + (unsigned)win_u8(win, WIN_CURSOR_TILE_Y);

    return (uint16_t)((unsigned)win_u16(win, WIN_TILE_BASE) + 2u
                    + (unsigned)win_u8(win, WIN_CURSOR_X)
                    + (wpx >> 3)
                    + GRID_TM3_ROW_STRIDE * row_raw);
}

/* ---------------------------------------------------------------------
 * tm3 的行内像素游标就存在 WIN_TILE_OFFSET（0x18）里（2026-12-02 BUG-25）
 *
 * 为什么不再「从字符串反推」：w_px 原先是 grid_width_adv() 每字重算，
 * 而字符串里 `FD xx`（玩家名/对手名等运行时内联占位符）在源码里只有
 * 2 字节，重算只能给它算 8px；引擎运行时却把整段名字（本例 3 字 = 24px）
 * 内联打印进来。于是「\01的电脑」里的「的」按 w_px=8 落址，比实际位置
 * 左移 2 列，把名字的「ウ」「キ」两格直接覆盖 —— 这就是 PC 菜单显示
 * 「ユ的电脑」/开始菜单「1ツキ」的真正根因，与落址公式无关。
 *
 * tm3 原版落址只用 curX+curTX（反汇编 0x080034A8），不读 TILE_OFFSET，
 * 所以这个字段在 tm3 窗里是空闲的，正好用来存「本行已画出的真实像素」：
 * 画完一个字就按**实际步进**累加，下一字直接读它，不依赖字符串解析。
 * 换行(0xFE)/翻页(0xFB)/新串首字(index==0 且 curTX==0) 时归零。
 * ------------------------------------------------------------------- */
static unsigned grid_tm3_wpx(const TextPrinter *win)
{
    return (unsigned)win_u16(win, WIN_TILE_OFFSET);
}

static void grid_tm3_wpx_set(TextPrinter *win, unsigned px)
{
    win_set_u16(win, WIN_TILE_OFFSET, (uint16_t)px);
}

/* ★ 2026-11-24 BUG-12：buffered 窗每字缓冲字节数。
 *
 * 结论：**保持原版 64B/字，不做 128B**。
 *
 * 一度想改成 128B（16px 宽）来容纳 9px 墨迹，但实测火红汉化版：
 *   队伍「喷火龙」9px 墨迹 + 1px 空 = 10px 步进
 *   战斗「哈克龙」27px 三字连排 = 9px 步进、零空隙
 * 火红是**紧凑排列**，不是每字 16px。128B 会变成「火　焰　鸡」稀疏效果。
 *
 * 正确做法：64B 单元（8px 宽 × 16px 高）+ adv=9。
 *   adv=9 时 phase 八相 0..7，字 N 的墨迹从第 N 个 8px 格的第 phase 列开始，
 *   第 9 个像素落到下一格第 0 列 —— 正好被下一字的 phase 挑回逻辑保留
 *   （grid_load 里 `x < phase` 挑回上一字右缘）。相邻字自然咬合，
 *   屏幕效果 9px/字，与火红一致，且 6 字容量不变。
 *
 * 为什么不能用 adv=10 + 64B：phase=6 时 delta=(6+10)>>3=2 → rel 跳格，
 * 第 4 个字直接丢失（实测 w=30 时 rel 从 2 跳到 4）。 */
#define BUF_NAME_AREA_START  0x02000520u

static unsigned grid_buf_cell(TextPrinter *win)
{
    /* 名字区与 HP 区都是 64B/字（原版口径）。保留此函数是为了让
     * grid_emit / grid_load / grid_fill_blank_cell 共用同一口径，
     * 将来若要再分档只需改这里。 */
    (void)win;
    return GRID_PAIR_BYTES;
}

/* 前向声明：grid_fill_blank_cell 需要它（定义在 §3 末尾） */
static uint8_t grid_bg(TextPrinter *win);
/* 前向声明：血条名字区 up 片装饰（定义在 §3 末尾） */
static void grid_healthbox_decoration(uint8_t *p);

/* buffered 窗的空白格：把当前字的单元刷成背景色并推进指针。
 *
 * 为什么必须刷（BUG-5）：HP 串首字符是空格 0x00，若不刷就保留上一条串
 * （等级）留在同一位置的字模 → 等级 36 的首位「3」变成 HP 的 377。
 *
 * ★ 2026-11-24 BUG-12：落址照原版「指针累加」（win[0x20]），
 * 不是 base + cursorTileX*64。刷 64B（一个单元）后指针 +64，
 * 与原版 0x080033A6 完全一致。 */
static void grid_fill_blank_cell(TextPrinter *win)
{
    uint32_t addr = win_u32(win, WIN_TILE_DATA);
    uint8_t bg = grid_bg(win);
    uint32_t v = (uint32_t)bg * 0x11111111u;
    uint32_t *d = (uint32_t *)(uintptr_t)addr;
    unsigned i;

    /* ★ BUG-15/16：up 片写原版 0x2B 装饰（row0-1 透明 + row2-7 渐变），
     * 不能刷成单一 bg —— 那会盖住血条框上边框和底色渐变（白底方块）。
     * 下片（dn, row8..15）才是字形区，按 bg 刷空。 */
    grid_healthbox_decoration((uint8_t *)(uintptr_t)addr);
    for (i = GRID_PAIR_BYTES / 8u; i < GRID_PAIR_BYTES / 4u; ++i)
        d[i] = v;
    win_set_u32(win, WIN_TILE_DATA, addr + GRID_PAIR_BYTES);
}

/* =====================================================================
 * 行尾残留清理（BUG-11，2026-11-23）
 *
 * 现象：存档确认框第一行「要把至今为止的活跃表现」右侧多出一串半截假名，
 *   而 origin 同位置是空白。
 *
 * 根因（动态实测）：原版这句日文更长，第一行占满 col4..25；汉化后 12px
 *   汉字各占 2 列，同样的 12 个字只排到 col20。col21..25 这 5 个格子的
 *   tilemap 表项是**原版那一轮打印留下的**（`474..478`），我们这轮既没
 *   覆盖它们、也没清掉。而「现」字占的 `0x1DB/0x1DC`（band7 col19 本征）
 *   正好等于 col22/23 指着的那两项 ⇒ 那两格也显示「现」。
 *
 * 为什么不能靠「迁址」绕开：`grid_tile_find_free` 只肯用「非本征」空位，
 *   而公式区 3..498 被 8 band × 31 列正好占满，全被
 *   grid_tile_is_other_col_natural 禁掉 ⇒ 永远 0xFFFF（实测 alt=65535）。
 *
 * ── 判据（三次实测收敛，前两版都有严重副作用）──────────────────
 *   ① 在 0xFF 清 → 开始菜单 8 项全消失（菜单是「一项一次独立打印」，
 *      每项以 0xFF 结束且光标已回行首，整行被抹平）。
 *   ② 在 0xFE 清、从光标列清到表宽 → 背包列表第 6/7 项被削
 *      （y=104..119 实测）。背包列表行内也带 0xFE，光标右侧还有
 *      **同一行尚未打印**的列。
 *
 *   最终判据：从光标列往右，只清**连续指向公式区**（TB+2 .. TB+2+8*62）
 *   的格子；遇到非公式区（空白 tile / 框体装饰 / UI 图标）立刻停。
 *   实测依据：
 *     · 存档框 col21..25 = 474..478 全在公式区 → 清掉，残字消失；
 *       col26 起 = 623/625/622 是框体装饰（原版也有）→ 停，装饰不受损。
 *     · 背包列表 col20 起就是空白 tile 1 → 立刻停，列表不被误削
 *       （第二版「从光标清到表宽」曾把滚动帧削掉 822 px）。
 * ===================================================================== */
/* ---------------------------------------------------------------------
 * tm3 线性落址的行内表项范围（2026-12-02，BUG-24）
 *
 * 原版 0x080034A8：tile = TB + 2 + col + 30 * row。
 * 所以**第 row 行**的表项只会落在 [TB+2+30*row, TB+2+30*row+30)，
 * 且随行号平移。旧清尾代码沿用 band 时代的固定区间 [TB+2, TB+2+8*62)，
 * 行号稍大就越界 → 「判停」立刻 break、「判清」跳过下半片。
 * 实测（pc_storage 20261202T224832 帧 117）：row15 上半片被清成 002、
 * row16 下半片 1F6..1FA 留在 498 之外 → 屏幕上剩半截假名。
 * ------------------------------------------------------------------- */
static int grid_tm3_row_bounds(TextPrinter *win, unsigned row,
                               unsigned *lo, unsigned *hi)
{
    uint16_t tb = win_u16(win, WIN_TILE_BASE);
    unsigned base = (unsigned)tb + 2u + GRID_TM3_ROW_STRIDE * row;

    if (base + GRID_TM3_ROW_STRIDE > GRID_TM3_TILE_LIMIT)
        return 0;
    *lo = base;
    *hi = base + GRID_TM3_ROW_STRIDE;
    return 1;
}

/* 清 [row0,row1] 每一行里、指向本行线性段的表项；其他 tile（框体/图标/
 * 空白）一律不动。start_col 是「本行最后一个字之后的第一列」。 */
static void grid_clear_rows_tm3(TextPrinter *win, unsigned row0, unsigned row1,
                                unsigned start_col, unsigned right_col)
{
    const uint8_t *tpl = win_template(win);
    uint16_t *map;
    uint16_t blank;
    unsigned r, x, lo, hi;

    if (!tpl || grid_is_buffered(win))
        return;
    map = (uint16_t *)(void *)(uintptr_t)win_u32(tpl, TPL_TILEMAP);
    if (!map)
        return;
    blank = (uint16_t)(win_u16(win, WIN_TILE_BASE) + 1u);
    for (r = row0; r <= row1 && r < GRID_TILEMAP_W; ++r) {
        if (!grid_tm3_row_bounds(win, r, &lo, &hi))
            continue;
        for (x = start_col; x < GRID_TILEMAP_W && x < right_col; ++x) {
            unsigned v = grid_tilemap_entry(map, x, r);

            if (v >= lo && v < hi)
                grid_tilemap_set(map, x, r, blank);
        }
    }
}

static int grid_row_has_tm3(const uint16_t *map, unsigned r, TextPrinter *win)
{
    unsigned x, lo, hi;

    if (!grid_tm3_row_bounds(win, r, &lo, &hi))
        return 0;
    for (x = 0u; x < GRID_TILEMAP_W; ++x) {
        unsigned v = grid_tilemap_entry(map, x, r);

        if (v >= lo && v < hi)
            return 1;
    }
    return 0;
}

static void grid_clear_row_tail(TextPrinter *win, uint16_t ctrl_index)
{
    const uint8_t *tpl = win_template(win);
    uint16_t *map;
    unsigned ty, x, blank, arena, arena_end, start;
    uint16_t tb;

    /* tm3：线性落址，按行范围清，且起点由**真实已打印像素**决定。
     * 起点 = curX + ceil(w_px/8)：12px 字占 1.5 列，必须从「最后一笔
     * 墨迹之后的第一列」开始，不能用光标 +1（实测会把 12px 字的右半
     * 削掉，见 BUG-24）。 */
    if (grid_is_tm3(win)) {
        /* 起点 = curX + ceil(w_px/8)：12px 字占 1.5 列，必须从「最后一笔
         * 墨迹之后的第一列」开始，不能用光标 +1（实测会把 12px 字的右半
         * 削掉，见 BUG-24）。w_px 用**真实像素游标**（BUG-25），不再从
         * 字符串反推：FD 玩家名占位符在源码里只有 2 字节，反推会少算。 */
        unsigned wpx = grid_tm3_wpx(win);
        unsigned start = (unsigned)win_u8(win, WIN_CURSOR_X)
                       + ((wpx + 7u) >> 3);
        uint8_t fn = win_u8(win, WIN_FONTNUM_REAL);
        unsigned adv = (fn == 2u || fn == 4u)
                       ? CHS_GLYPH_ADVANCE_SMALL : CHS_GLYPH_ADVANCE_PX;
        const uint8_t *text = (const uint8_t *)(uintptr_t)
            win_u32(win, WIN_TEXT_PTR);
        unsigned right = grid_text_right(win, text, adv);

        ty = grid_cursor_ty(win);
        grid_clear_rows_tm3(win, ty, ty + 1u, start, right);
        return;
    }

    if (!tpl || grid_is_buffered(win))
        return;
    map = (uint16_t *)(void *)(uintptr_t)win_u32(tpl, TPL_TILEMAP);
    if (!map)
        return;

    tb = win_u16(win, WIN_TILE_BASE);
    blank = (unsigned)tb + 1u;
    arena = (unsigned)tb + 2u;
    arena_end = arena + GRID_SEG_COUNT * GRID_SEG_TILES;
    ty = grid_cursor_ty(win);
    start = (unsigned)win_u8(win, WIN_CURSOR_X)
          + (unsigned)win_u8(win, WIN_CURSOR_TILE_X);
    /* 从光标格的**下一格**开始清：光标格可能正是本行最后一个字
     * （12px 的第二列），碰它会把字削掉（实测 col20 被清成空白，
     * 正是「现」的右半列）。 */
    if (start + 1u < GRID_TILEMAP_W)
        start += 1u;

    {
        uint8_t fn = win_u8(win, WIN_FONTNUM_REAL);
        unsigned adv = (fn == 2u || fn == 4u)
                       ? CHS_GLYPH_ADVANCE_SMALL : CHS_GLYPH_ADVANCE_PX;
        const uint8_t *text = (const uint8_t *)(uintptr_t)
            win_u32(win, WIN_TEXT_PTR);
        unsigned right = grid_text_right(win, text, adv);

        /* 只清到当前文本自己的右边界；同一 tilemap 右侧可能还有
         * 背包列表等其它文本（BUG-38）。 */
        if (right > GRID_TILEMAP_W)
            right = GRID_TILEMAP_W;
        for (x = start; x < GRID_TILEMAP_W && x < right; ++x) {
            unsigned v0 = grid_tilemap_entry(map, x, ty);
            unsigned v1 = grid_tilemap_entry(map, x, ty + 1u);

            /* 只用上半行（ty）判停：12px 字的**离屏副本**落在 ty+1 行，
             * 那里的表项会指向公式区之外（实测存档框 r16 col21 = 504），
             * 拿它判停会导致一格都清不掉。 */
            if (v0 < arena || v0 >= arena_end)
                break;                /* 非公式区：属于框体/UI，停手 */

            grid_tilemap_set(map, x, ty, (uint16_t)blank);
            /* 下半行只在它确实指向公式区时才一并清，避免误伤离屏副本。 */
            if (v1 >= arena && v1 < arena_end)
                grid_tilemap_set(map, x, ty + 1u, (uint16_t)blank);
        }
    }
}

/* =====================================================================
 * 消息框文本区清（BUG-19，2026-12-02）
 *
 * 机理（源码+反汇编+GDB 实测）：野外消息框走 field_message_box →
 *   Contest_StartTextPrinter → 文本源是 gStringVar4(0x020231F0) 区。
 *   游戏虽会对 tm3 调 Text_ClearWindow，但它清的是「原版字库 tile」那一套；
 *   我们的 12px 字形写进本窗 arena(TB+2..TB+2+8*62) 并让 tilemap 指向 arena，
 *   复用消息框时旧的 arena 表项不在它清算范围 → 行尾残字/缺半。
 *   故在新串开头把本窗**文本区 4 个 tile 行**（窗口相对 rows 0..3）里指向
 *   本窗 arena 的表项清回空白(TB+1)。只动本窗 tilemap / 本窗 arena，
 *   其它窗口（不同 TB / 不同 tilemap）天然不受影响。
 * ===================================================================== */
static void grid_clear_msgbox_area(TextPrinter *win, unsigned ty0, unsigned nrows)
{
    const uint8_t *tpl = win_template(win);
    uint16_t *map;
    unsigned ty, x, blank, arena, arena_end;
    uint16_t tb;

    /* tm3：按「每一行自己的线性段」清。旧固定区间在 row>=14 时下半片
     * 落到 498 之外，清不到 → 半截假名残留（BUG-24 实测）。 */
    if (grid_is_tm3(win)) {
        grid_clear_rows_tm3(win, ty0, ty0 + nrows - 1u, 0u,
                            GRID_TILEMAP_W);
        return;
    }

    if (!tpl || grid_is_buffered(win))
        return;
    map = (uint16_t *)(void *)(uintptr_t)win_u32(tpl, TPL_TILEMAP);
    if (!map)
        return;
    tb = win_u16(win, WIN_TILE_BASE);
    blank = (unsigned)tb + 1u;
    arena = (unsigned)tb + 2u;
    arena_end = arena + GRID_SEG_COUNT * GRID_SEG_TILES;
    for (ty = ty0; ty < ty0 + nrows && ty < GRID_TILEMAP_W; ++ty) {
        for (x = 0u; x < GRID_TILEMAP_W; ++x) {
            unsigned v = grid_tilemap_entry(map, x, ty);

            if (v >= arena && v < arena_end)
                grid_tilemap_set(map, x, ty, (uint16_t)blank);
        }
    }
}

/* 清当前光标格（tilemap 表项 → 空白 tile），用于摘要「威力/命中」数字窗
 * 的前导空格：原版空格会 DrawSpace 擦掉旧数字，我们的非 buffered 空格
 * 过去只推进不重绘，导致 100→75 留下前导 1（BUG-43）。 */
static void grid_clear_current_cell(TextPrinter *win)
{
    const uint8_t *tpl = win_template(win);
    uint16_t *map;
    unsigned x, y;

    if (!tpl || grid_is_buffered(win))
        return;
    map = (uint16_t *)(void *)(uintptr_t)win_u32(tpl, TPL_TILEMAP);
    if (!map)
        return;
    x = (unsigned)win_u8(win, WIN_CURSOR_X)
      + (unsigned)win_u8(win, WIN_CURSOR_TILE_X);
    y = grid_cursor_ty(win);
    if (x < GRID_TILEMAP_W) {
        uint16_t blank = (uint16_t)(win_u16(win, WIN_TILE_BASE) + 1u);

        /* BUG-43：12px 字模上下两片分别是 ty / ty+1。
         * 旧实现只清 ty，数字 100→95 时旧「1」的下半片仍挂在 ty+1，
         * 屏上留下半个 1。两行一起清才是完整的一格。 */
        grid_tilemap_set(map, x, y, blank);
        if (y + 1u < GRID_TILEMAP_W)
            grid_tilemap_set(map, x, y + 1u, blank);
    }
}

static int grid_is_summary_window(TextPrinter *win);   /* 定义在下方模板区 */

/* 字符串里是否还有可打印字形（F7/PCS）。空串/只有 FC 控制码 → 0。
 * BUG-44：状态标签改成专用 tile 直写后，游戏原来的「状态」串被置空；
 * 它的摘要窗仍会在 row17 触发下面的 1..4 列清格，把 C 行 Lv 数字的
 * 下半片清掉（实测 tile 0x21D 被写成 D002）。空串跳过清格即可。 */
static int grid_text_has_visible(const uint8_t *text)
{
    unsigned i = 0u;

    if (!text)
        return 0;
    while (i < 64u && text[i] != 0xFFu) {
        uint8_t c = text[i];

        if (c == 0xF7u && i + 3u < 64u)
            return 1;
        if (c == 0xFCu) {
            i += 2u + fc_arg_count((i + 1u < 64u) ? text[i + 1u] : 0u);
            continue;
        }
        if (c < 0xFAu)
            return 1;
        ++i;
    }
    return 0;
}

/* 摘要左侧「威力/命中」标签行：模板与招式名共用，且 12px 标签会
 * 留下上一招/上一标签的 tile 残墨。打印新标签前清掉 1..4 列 4 格
 * （只对 cursorX==1 的摘要标签窗生效，不动招式名 cursorX=15）。 */
static void grid_clear_summary_label_cells(TextPrinter *win)
{
    const uint8_t *tpl = win_template(win);
    const uint8_t *text;
    uint16_t *map;
    unsigned x, y;

    if (!tpl || grid_is_buffered(win) || !grid_is_summary_window(win))
        return;
    if (win_u8(win, WIN_CURSOR_X) != 1u)
        return;
    /* 只服务对战技能页（page 2）的「威力/命中」标签。华丽大赛页
     * （page 3）的「表演/干扰」也用 cursorX==1 的摘要标签窗，清格会把
     * 「干」字打坏（黑竖条）；page 2 以外一律不清。 */
    if (*(volatile uint8_t *)(uintptr_t)0x0201800Bu != 2u)
        return;
    text = (const uint8_t *)(uintptr_t)win_u32(win, WIN_TEXT_PTR);
    if (!grid_text_has_visible(text))
        return;
    map = (uint16_t *)(void *)(uintptr_t)win_u32(tpl, TPL_TILEMAP);
    if (!map)
        return;
    y = grid_cursor_ty(win);
    /* 只服务「威力/命中」标签行（top=15/17）。摘要页还有 cursorX==1 的
     * 「/种族名」打印（top=14）；若在这里一并清 1..4 列，会把种族名
     * 前 3 字的上半格擦成空白（GDB 写监视 0x0600F384：D1B9 → D002），
     * 屏上只剩下半截，形成「サボテン+仙人掌」式的错位残字。 */
    if (y != 15u && y != 17u)
        return;
    for (x = 1u; x <= 4u; ++x)
        grid_tilemap_set(map, x, y,
                         (uint16_t)(win_u16(win, WIN_TILE_BASE) + 1u));
}

/* =====================================================================
 * 换段清页（BUG-21，2026-12-02）
 *
 * 现象：紫堇市 boy 三段对话，第 2/3 页行尾浮着半字/上标碎屑。
 *
 * 机理（动态实测）：
 *   · 三段是**同一条字符串**，靠 0xFB 换段；PrintNextChar 的 index 一路
 *     递增（46 → 125 → 163），index==0 的 grid_clear_msgbox_area 只在
 *     第一段跑过一次，后面两段不再触发。
 *   · 引擎换段时只清「原版字库」那一套，我们 arena 的表项不在清算范围
 *     （归档静态分析：官方引擎从不擦旧像素，FillWindow 清不到 arena）。
 *   · tilemap 实测（translated 033，TB=1）：row15 col19..25 仍是上一段
 *     更长的行留下的 arena 表项（tile 472..478）；row16 同列还有
 *     502..508。多出来的列就是屏幕上的碎屑。
 *   · 曾试过「0xFB 时清文本区」：0xFB 只是等待，当前页还要留在屏幕上
 *     等玩家按键；在 0xFB 当场清会把**本页正文提前抹掉**（实测 023 帧
 *     变成空框只剩心形）。必须在玩家按键、引擎把光标复位到首行、
 *     打印下一页第一个字**之前**清。
 *
 * 判据：
 *   ① 时机：index>0、curTX==0（光标已回行首）、ty>=15，且**上面 3 行
 *     没有本窗 arena 表项** —— 说明光标在文本区首行（页首）；普通换行
 *     时光标在第二/三行，上面还有正文，天然跳过。
 *   ② 只清 [arena, arena_end) 的表项，与 BUG-19 同口径，不碰框体/UI。
 *   ③ 只在「左对齐 + 屏幕下半」的消息框调用，开始菜单等 ty<15 的排除。
 * ===================================================================== */
static int grid_row_has_arena(const uint16_t *map, unsigned ty,
                              unsigned arena, unsigned arena_end)
{
    unsigned x;

    for (x = 0u; x < GRID_TILEMAP_W; ++x) {
        unsigned v = grid_tilemap_entry(map, x, ty);

        if (v >= arena && v < arena_end)
            return 1;
    }
    return 0;
}

static void grid_clear_page_start(TextPrinter *win)
{
    const uint8_t *tpl = win_template(win);
    uint16_t *map;
    unsigned ty, r, i, x, blank, arena, arena_end;
    uint16_t tb;

    /* tm3：判据改为「上面 3 行里有没有本行线性段的表项」，清也按行范围清。 */
    if (grid_is_tm3(win)) {
        if (!tpl)
            return;
        map = (uint16_t *)(void *)(uintptr_t)win_u32(tpl, TPL_TILEMAP);
        if (!map)
            return;
        ty = grid_cursor_ty(win);
        for (i = 1u; i <= 3u; ++i) {
            if (ty < i)
                break;
            r = ty - i;
            if (grid_row_has_tm3(map, r, win))
                return;
        }
        grid_clear_rows_tm3(win, ty, ty + 3u, 0u, GRID_TILEMAP_W);
        return;
    }

    if (!tpl || grid_is_buffered(win))
        return;
    map = (uint16_t *)(void *)(uintptr_t)win_u32(tpl, TPL_TILEMAP);
    if (!map)
        return;
    tb = win_u16(win, WIN_TILE_BASE);
    blank = (unsigned)tb + 1u;
    arena = (unsigned)tb + 2u;
    arena_end = arena + GRID_SEG_COUNT * GRID_SEG_TILES;

    ty = grid_cursor_ty(win);
    /* 只有「光标回到文本区首行」才算页首：上面 3 行里只要还有 arena
     * 表项，说明上面还有本段正文，当前只是普通换行 → 不清。 */
    for (i = 1u; i <= 3u; ++i) {
        if (ty < i)
            break;
        r = ty - i;
        if (grid_row_has_arena(map, r, arena, arena_end))
            return;
    }

    for (r = ty; r < ty + 4u && r < GRID_TILEMAP_W; ++r) {
        for (x = 0u; x < GRID_TILEMAP_W; ++x) {
            unsigned v = grid_tilemap_entry(map, x, r);

            if (v >= arena && v < arena_end)
                grid_tilemap_set(map, x, r, (uint16_t)blank);
        }
    }
}

#ifdef GRID_DIAG
static void diag_write(unsigned slot, const uint8_t *r)
{
    volatile uint8_t *p =
        (volatile uint8_t *)(uintptr_t)(DIAG_BASE + slot * DIAG_RECB);
    unsigned i;
    for (i = 0u; i < DIAG_RECB; ++i)
        p[i] = r[i];
}

static unsigned diag_slot(void)
{
    volatile uint32_t *seqp =
        (volatile uint32_t *)(uintptr_t)(DIAG_BASE + DIAG_SEQP);
    uint32_t seq = *seqp;
    *seqp = seq + 1u;
    return (unsigned)(seq & (DIAG_RECS - 1u));
}

static void diag_emit(unsigned tag, unsigned code, unsigned phase,
                      TextPrinter *win, const GridTarget *t, unsigned t0,
                      unsigned fg, unsigned bg)
{
    const uint8_t *tpl = win_template(win);
    uint32_t textptr = win_u32(win, WIN_TEXT_PTR);
    uint8_t r[DIAG_RECB];
    unsigned i;
    for (i = 0u; i < DIAG_RECB; ++i)
        r[i] = 0u;
    r[0] = (uint8_t)tag;
    r[1] = (uint8_t)(code & 0xFFu);
    r[2] = (uint8_t)((code >> 8) & 0xFFu);
    r[3] = (uint8_t)phase;
    r[4] = (uint8_t)t->cx;
    r[5] = (uint8_t)t->rel;
    r[6] = (uint8_t)t->col;
    r[7] = (uint8_t)((win_u8(win, WIN_FONTNUM_REAL) & 0x7Fu)
                     | (t->buffered ? 0x80u : 0u));   /* 低7位 = fontNum */
    r[8] = (uint8_t)(t0 & 0xFFu);
    r[9] = (uint8_t)((t0 >> 8) & 0xFFu);
    r[10] = (uint8_t)fg;
    r[11] = (uint8_t)bg;
    r[12] = win_u8(win, WIN_COLOR_C);
    r[13] = win_u8(win, WIN_COLOR_D);
    r[14] = win_u8(win, WIN_COLOR_E);
    r[15] = win_u8(win, WIN_PALETTE);
    if (tpl) {
        r[16] = tpl[5];
        r[17] = tpl[6];
        r[18] = tpl[7];
        r[19] = tpl[8];
    }
    r[20] = (uint8_t)(textptr & 0xFFu);
    r[21] = (uint8_t)((textptr >> 8) & 0xFFu);
    r[22] = (uint8_t)((textptr >> 16) & 0xFFu);
    r[23] = (uint8_t)((textptr >> 24) & 0xFFu);
    /* BUG-11 诊断：把撞车规避的判定输入一起记下来。
     *   r[7] bit7 = buffered；这里借用 t->buffered 之后的空闲位不现实，
     *   改用 r[19]（tpl[8]，本就在 BUG-11 排查中无用）存标志：
     *     bit0 = dialogue 判据是否成立
     *     bit1 = grid_tile_taken 是否判「t0/t0+1 被别人引用」
     *   只在 GRID_DIAG 构建里存在。 */
    {
        int _dlg = (grid_cursor_ty(win) >= 14u
                    && win_u8(win, WIN_CURSOR_X) < 20u);
        uint32_t _used[GRID_TILE_BITS / 32u];
        int _tk = grid_tile_taken(win, t->col,
                                  grid_tile(win, t->col), _used);
        r[19] = (uint8_t)((_dlg ? 1u : 0u) | (_tk ? 2u : 0u));
    }
    diag_write(diag_slot(), r);
}

/* 控制码 / 越界保护只占一条记录，code 塞 t0 或控制码。 */
static void diag_ctrl(unsigned tag, unsigned code, uint16_t index)
{
    uint8_t r[DIAG_RECB];
    unsigned i;
    for (i = 0u; i < DIAG_RECB; ++i)
        r[i] = 0u;
    r[0] = (uint8_t)tag;
    r[1] = (uint8_t)(code & 0xFFu);
    r[2] = (uint8_t)((code >> 8) & 0xFFu);
    r[14] = (uint8_t)(index & 0xFFu);
    r[15] = (uint8_t)((index >> 8) & 0xFFu);
    diag_write(diag_slot(), r);
}

/* tag=9：写完立刻回读：上半片 row3/row4 + 下半片 row3/row4 各 4B。
 * 用于分辨「写错地址」与「写完又被别人覆盖」。 */
static void diag_read(unsigned t0, uint32_t base, unsigned wpx,
                      unsigned phase, TextPrinter *win)
{
    uint8_t r[DIAG_RECB];
    const uint8_t *a = (const uint8_t *)(uintptr_t)(base + 32u * (uint32_t)t0);
    const uint8_t *b = (const uint8_t *)(uintptr_t)
        (base + 32u * (uint32_t)(t0 + GRID_TM3_ROW_STRIDE));
    unsigned i;

    for (i = 0u; i < DIAG_RECB; ++i)
        r[i] = 0u;
    r[0] = 9u;
    r[1] = (uint8_t)(t0 & 0xFFu);
    r[2] = (uint8_t)((t0 >> 8) & 0xFFu);
    r[3] = (uint8_t)phase;
    r[4] = win_u8(win, WIN_CURSOR_X);
    r[5] = (uint8_t)((unsigned)win_u8(win, WIN_CURSOR_Y)
                     + (unsigned)win_u8(win, WIN_CURSOR_TILE_Y));
    r[6] = (uint8_t)(wpx >> 3);
    r[7] = win_u8(win, WIN_CURSOR_TILE_X);
    for (i = 0u; i < 4u; ++i) {
        r[8u + i] = a[12u + i];
        r[12u + i] = a[16u + i];
        r[16u + i] = b[12u + i];
        r[20u + i] = b[16u + i];
    }
    diag_write(diag_slot(), r);
}

/* tag=2：真正写进 VRAM 前一刻的快照。r[1..2]=t0，r[8..11]=p0 第 0 行，
 * r[12..15]=p0 第 3 行，r[16..19]=p0 第 4 行（用于确认「写的是不是这个字」）。 */
static void diag_store(unsigned t0, const uint8_t *p0)
{
    uint8_t r[DIAG_RECB];
    unsigned i;
    for (i = 0u; i < DIAG_RECB; ++i)
        r[i] = 0u;
    r[0] = 2u;
    r[1] = (uint8_t)(t0 & 0xFFu);
    r[2] = (uint8_t)((t0 >> 8) & 0xFFu);
    for (i = 0u; i < 4u; ++i) {
        r[8u + i] = p0[i];
        r[12u + i] = p0[12u + i];
        r[16u + i] = p0[16u + i];
    }
    diag_write(diag_slot(), r);
}

/* ★ 2026-11-26 新增：把 p0/p1 各 64 字节原样落到 EWRAM，用于排查
 * 「phase=4 时 sx=5,6 的墨没出现在屏幕上」。
 *
 * 为什么需要它：GDB 断在合并写回点只能看到「写进 VRAM 的值」，
 * 无法区分「p1 本身是 0」和「p1 有值但被合并条件跳过」。这个快照
 * 直接给出 p1 的原始内容，一次跑就能定案。
 *
 * 布局：0x0203E200 起，16 条环形，每条 136B：
 *   [0..1] gidx  [2] phase  [3] ncols
 *   [4..67]   p0 64B
 *   [68..131] p1 64B
 *   [132..135] 保留
 * 写指针在 +0x1F00（uint32）。 */
static void diag_pair(unsigned gidx, unsigned phase, unsigned ncols,
                      const uint8_t *p0, const uint8_t *p1)
{
    volatile uint32_t *seqp =
        (volatile uint32_t *)(uintptr_t)(DIAG_P1BASE + DIAG_P1SEQP);
    uint32_t seq = *seqp;
    uint8_t *base = (uint8_t *)(uintptr_t)(DIAG_P1BASE
                                           + (seq & (DIAG_P1RECS - 1u)) * DIAG_P1RECB);
    unsigned i;

    *seqp = seq + 1u;
    base[0] = (uint8_t)(gidx & 0xFFu);
    base[1] = (uint8_t)((gidx >> 8) & 0xFFu);
    base[2] = (uint8_t)phase;
    base[3] = (uint8_t)ncols;
    for (i = 0u; i < GRID_PAIR_BYTES; ++i) {
        base[4u + i] = p0[i];
        base[68u + i] = p1[i];
    }
}
#endif

/* 背包列表 tpl（GDB）；列表内底在 tile Y=16/17，Y≥18 是框底/箭头带。 */
#define BAG_LIST_TEMPLATE 0x081BB544u

static int grid_is_bag_list(TextPrinter *win)
{
    const uint8_t *tpl = win_template(win);

    return tpl != 0
        && (((uintptr_t)tpl & ~1u) == (uintptr_t)BAG_LIST_TEMPLATE);
}

/* 摘要页窗口（GDB 20261206T190459 实测）：
 *   0x081BB5BC = 招式列表/威力命中数字窗（curX=7 curY=17）
 *   0x081BB484 = 招式名/左侧标签窗
 *   0x081BB43C = 招式详情/PP 窗
 * 它们与描述窗共用 tilemap 0x0600F000，且 curX<10、curY>=15，
 * 会被 BUG-19 的「消息框 4 行清」误命中，导致「对战技能」页
 * 按 A 后威力/命中标签与右侧描述被清掉（BUG-42）。 */
#define SUMMARY_MOVES_TEMPLATE  0x081BB5BCu
#define SUMMARY_INFO_TEMPLATE   0x081BB484u
#define SUMMARY_DETAIL_TEMPLATE 0x081BB43Cu

static int grid_is_summary_window(TextPrinter *win)
{
    const uint8_t *tpl = win_template(win);
    uintptr_t p;

    if (!tpl)
        return 0;
    p = (uintptr_t)tpl & ~1u;
    return p == (uintptr_t)SUMMARY_MOVES_TEMPLATE
        || p == (uintptr_t)SUMMARY_INFO_TEMPLATE
        || p == (uintptr_t)SUMMARY_DETAIL_TEMPLATE;
}

static int grid_is_summary_number_window(TextPrinter *win)
{
    const uint8_t *tpl = win_template(win);

    return tpl != 0
        && (((uintptr_t)tpl & ~1u) == (uintptr_t)SUMMARY_MOVES_TEMPLATE);
}


/* 把两列 64B 写回 VRAM/缓冲，并给每列写一次 tilemap 表项。
 * 非缓冲时若 tile 号会越过 0x1F0（UI 图标段）→ 整字不写，只推进游标。
 *
 * 12px（ncols>1）不能迁 tile（phase=4 共享列）；若本征对已被**其它
 * tilemap 格**占用（典型：row&7 别名让 y=18 与 y=2 抢 band1），再写会
 * 把上一行墨迹踩成「钢翼机关枪 / 闭背包」类串行。此时只推进游标、不写
 * VRAM/表项 —— 溢出行宁可缺字，也不毁已占用行。
 *
 * 背包列表 Y≥18：原版列表底在 16；写到 18 会渗黄框外并踩背包图 tile
 *（切招式页再切回撞 UI）。只推进、不写。 */
static void grid_emit(TextPrinter *win, GridTarget *t,
                      const uint8_t *p0, const uint8_t *p1,
                      unsigned ncols, unsigned delta, unsigned phase,
                      unsigned width_px, unsigned width_tokens, unsigned adv_px)
{
    unsigned c;
    uint16_t t0;
    uint32_t used[GRID_TILE_BITS / 32u];
    int bag = grid_is_bag_list(win);
    int dialogue = (grid_cursor_ty(win) >= 14u
                    && win_u8(win, WIN_CURSOR_X) < 20u);

    if (!t->buffered) {
        /* === textMode 0：直写 TB+TILE_OFFSET，完全绕开网格与冲突规避 ===
         * 依据见 grid_tile_linear 上方 GDB 实测表与反汇编。
         * 只有 textMode 1 需要分配 tile；textMode 0 是纯累加器直写。 */
        if (win_u8(win, WIN_TEXTMODE) == 0u) {
            uint16_t lt = grid_tile_linear(win);

            /* 只做 10-bit tile 号硬边界保护，不迁址、不找空位。
             * 越界说明模板 TB 本身配错，不该由渲染层兜。 */
            if ((unsigned)lt + 2u * ncols > GRID_TILE_BITS) {
                diag_ctrl(3u, (uint32_t)lt, 0u);
                win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
                return;
            }
            grid_pair_store(p0, t->base + 32u * lt);
            if (ncols > 1u)
                grid_pair_store(p1, t->base + 32u * (lt + 2u));
            for (c = 0u; c < ncols; ++c) {
                /* 屏幕列与 tile 严格同步：第 c 列写到 col+c、指向 lt+2c */
                win_set_u8(win, WIN_CURSOR_TILE_X,
                           (uint8_t)(t->rel + c));
                UpdateTilemap_PreserveCursorX(win,
                    (uint16_t)(lt + 2u * c), (uint16_t)(lt + 2u * c + 1u));
            }
            /* 推进：TILE_OFFSET += 2*delta（铁律 ②，换行时游戏不清零，
             * 所以累加即正确，与 origin 逐字一致）。 */
            win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
            win_set_u16(win, WIN_TILE_OFFSET,
                        (uint16_t)(win_u16(win, WIN_TILE_OFFSET)
                                   + 2u * delta));
            return;
        }

        /* === textMode 3：原版线性落址（BUG-23 / A 方案）===
         * tile = TB + 2 + curX + (w_px>>3) + 30*(curY+curTY)
         * 上下半片分别在 t / t+30（反汇编 0x080034A8 实测）。
         * 不走 band 折叠、不走 grid_tile_resolved/claim 翻半区。 */
        if (grid_is_tm3(win)) {
            uint16_t t3 = grid_tile_tm3(win, width_px);
            unsigned extra = (ncols > 1u) ? (GRID_TM3_ROW_STRIDE + 1u)
                                          : GRID_TM3_ROW_STRIDE;
            unsigned c0 = width_px >> 3;
            /* 本字实际步进：CHS 由调用方给（12 / Small 10），PCS 传 0 ⇒ 8px。
             * 只有 TM3 需要它来累加像素游标（见 grid_tm3_wpx 注释）。 */
            unsigned adv = adv_px ? adv_px : CHS_GLYPH_ADVANCE_JP_PX;

            if ((unsigned)t3 + extra >= GRID_TM3_TILE_LIMIT) {
                diag_ctrl(3u, (uint32_t)t3, 4u);
                win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
                grid_tm3_wpx_set(win, width_px + adv);
                return;
            }
            diag_store(t3, p0);
            grid_tm3_store_col(p0, t->base, t3);
            if (ncols > 1u)
                grid_tm3_store_col(p1, t->base, (uint16_t)(t3 + 1u));
            diag_read(t3, t->base, width_px, phase, win);
#ifdef GRID_DIAG
            {
                /* 写完把整列（64B 上/下半片）回读进 136B 环形区，供离线逐行比对。 */
                uint32_t rb[(2u * GRID_PAIR_BYTES) / 4u];

                grid_tm3_load_col((uint8_t *)(void *)rb, t->base, t3);
                diag_pair(0x0F00u | ((unsigned)t3 & 0xFFu), 0u, ncols,
                          (const uint8_t *)(void *)rb,
                          (const uint8_t *)(void *)rb + GRID_PAIR_BYTES);
            }
#endif
            win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)c0);
            UpdateTilemap_PreserveCursorX(win, t3,
                (uint16_t)(t3 + GRID_TM3_ROW_STRIDE));
            if (ncols > 1u) {
                win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(c0 + 1u));
                UpdateTilemap_PreserveCursorX(win, (uint16_t)(t3 + 1u),
                    (uint16_t)(t3 + 1u + GRID_TM3_ROW_STRIDE));
            }
            /* ★ 游标必须落在「墨迹之后的第一个整列」= c0 + ncols。
             *   旧值 t->rel + delta = c0 + ((phase+adv)>>3)，对 12px 字
             *   恒为 +1 列，而字实际吃掉 2 列 ⇒ 引擎随后自己画的 ♥ 翻页
             *   标记（0xFB → DrawDownArrow）落在 c0+1，把最后一个字的
             *   右半盖掉（实测「分♥」只剩半个分）。ncols 由
             *   ceil((phase+ink)/8) 得出，正好是最后一笔墨迹之后的列。 */
            win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(c0 + ncols));
            /* 像素游标按**本字真实步进**累加（不看字符串），下一字直接用它落址。 */
            grid_tm3_wpx_set(win, width_px + adv);
            return;
        }

        if (bag
            && (grid_cursor_ty(win) >= 18u
                || (ncols > 1u
                    && t->col + (ncols - 1u) >= 26u))) {
#ifdef BAG_DBG
            bag_dbg(1u, win, t, ncols, 0u);
#endif
            win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
            return;
        }
        t0 = grid_tile_resolved(win, t->col, ncols);
        if (grid_is_summary_window(win)
            && win_u8(win, WIN_CURSOR_X) >= 2u
            && win_u8(win, WIN_CURSOR_X) <= 3u
            && grid_cursor_ty(win) == 17u
            && t0 >= 0x027u && t0 <= 0x02Fu) {
            /* BUG-43：摘要「命中」标签是 12px 文本，本征 tile 0x027..0x02D
             * 与描述窗同一 arena；描述 12px 字模按本征 0x027 写回，
             * 覆盖标签首字（GDB SummaryStore #18/#19 实证）。
             * 对战技能页固定搬到 0x1F0..0x1F7；华丽大赛页（page=3）的
             * 引擎原版日文标签会在 SummaryPage_After 之后重写 0x1F0..，
             * 所以 page=3 改落到空闲池 0x230..0x237（tilemap 无引用）。 */
            uint16_t label_base =
                (*(volatile uint8_t *)(uintptr_t)0x0201800Bu == 3u)
                ? 0x230u : 0x1F0u;
            t0 = (uint16_t)(label_base + (t0 - 0x027u));
        } else {
            if ((unsigned)t0 + 2u * (ncols - 1u) + 2u > GRID_TILE_LIMIT) {
#ifdef BAG_DBG
                if (bag) bag_dbg(2u, win, t, ncols, t0);
#endif
                diag_ctrl(3u, (uint32_t)t0, 0u);
                win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
                return;                               /* 保护 UI 图标，宁可不显示 */
            }
            if (ncols > 1u
                && !grid_cell_points_to(win, t->col, t0)
                && grid_tile_taken(win, t->col, t0, used)) {
                if (bag) {
#ifdef BAG_DBG
                    bag_dbg(3u, win, t, ncols, t0);
#endif
                    diag_ctrl(6u, (uint32_t)t0, 1u);   /* BUG-11：bag 分支拦截 */
                    win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
                    return;
                }
                if (dialogue) {
                    uint16_t alt = grid_tile_find_free(win, t->col, used);
                    diag_ctrl(6u, (uint32_t)alt, 2u);  /* BUG-11：记录 alt */
                    if (alt != 0xFFFFu
                        && (unsigned)alt + 2u * (ncols - 1u) + 2u
                           <= GRID_TILE_LIMIT)
                        t0 = alt;
                } else {
                    diag_ctrl(6u, (uint32_t)t0, 3u);   /* BUG-11：非对话，写本征 */
                }
                /* 非对话：写本征 */
            }
        }
        diag_store(t0, p0);
        grid_pair_store(p0, t->base + 32u * t0);
        if (ncols > 1u)
            grid_pair_store(p1, t->base + 32u * (t0 + 2u));
        for (c = 0u; c < ncols; ++c) {
            /* UpdateTilemap 按 (curX+curTX) 找表项；两列要分别写。
             * PreserveCursorX 防止原生函数把窗左缘 curX 推歪。 */
            win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->col + c - t->cx));
            UpdateTilemap_PreserveCursorX(win,
                (uint16_t)(t0 + 2u * c), (uint16_t)(t0 + 2u * c + 1u));
        }
#ifdef BAG_DBG
        if (bag)
            bag_dbg(0u, win, t, ncols, t0);
#endif
    } else {
        /* ★★ 2026-11-24 BUG-12 定案：buffered 落址必须照原版「指针累加」★★
         *
         * 原版 textMode 2（反汇编 0x0800338C，权威）：
         *   8003394  ldr  r1,[r5,#32]   ; r1 = win[0x20] = tileData 指针
         *   80033a2  bl   0x08003630    ; 画字（dst = r1）
         *   80033a6  ldr  r0,[r5,#32]
         *   80033a8  adds r0,#64        ; +64
         *   80033aa  str  r0,[r5,#32]   ; win[0x20] += 64   ★ 指针自己往前走
         *
         * ⇒ 原版落址 = **win[0x20] 指针本身**，`cursorTileX(0x1B)` 完全不参与。
         *   它只用于文本层列号（tilemap 用）。
         *
         * 我们之前用 `base + rel*64`（base 固定、rel 取 win[0x1B]），语义错了：
         *   GDB 实测 rel 序列 = 0 0 1 2 3 3 4  →  写址 0x520 0x520 0x560
         *   0x5A0 0x5E0 0x5E0 0x620  ⇒ 出现重复写址，后写覆盖前写，字丢失。
         *   VRAM 佐证：sprite8 行1/行2 被铺满 8 个 tile（64px），原版只用 2 个。
         *
         * 正确做法（与原版逐条对齐）：
         *   addr = win[0x20]            ← 指针，不是 base+rel
         *   写 addr
         *   win[0x20] = addr + 64       ← 推进指针
         *
         * 每字固定推进 64B（一个单元 = 8px 宽 × 16px 高 = 上片32B + 下片32B），
         * 与字库的 9px 墨迹如何咬合由 grid_draw_chs 的 phase 处理，
         * 落址本身永远只走 64B —— 这就是原版的设计。
         *
         * 注意：不能用 grid_buf_cell(win) 的返回值来推进（那会随窗变化），
         * 原版恒为 64。 */
        uint32_t addr = win_u32(win, WIN_TILE_DATA);
        unsigned i;

        /* ★★ 2026-11-26 A 路线：写入落址 + 指针推进用同一套「像素连续」公式 ★★
         *
         * 问题：原版每字固定 +64B（=8px 单元），但 Small 的
         * CHS_GLYPH_ADVANCE_SMALL 是 10px。10px 墨迹跨不满两个 8px 单元：
         *   第4字 phase=6 溢出 3px 到下一字的 p0 单元，
         *   而下一字 phase=0 时 grid_load 直接 return 不做挑回
         *   ⇒ 溢出的 3px 被抹掉（实测负电拍拍第4字只有 33/90）。
         *
         * ⚠ 只能修正**一处**，不能两处都修（2026-11-26 踩过：addr 修正 +
         *   推进量修正叠加 = 双重补偿，第5字跳到单元6、单元4 全空）。
         *
         * 选「修推进量」而不是「修 addr」：
         *   推进量改对了，addr 自然就是「上字的 addr + 上字实际占的单元数」，
         *   与原版「addr = base + N*64」的线性假设一致，无需额外补偿。
         *
         * 推进量公式：
         *   step = ((width_px + adv_px) >> 3) - (width_px >> 3)
         * adv=10 时：width 0→10 推 1 单元；20→30 推 1；30→40 推 2
         * （30>>3=3、40>>3=5，跳过单元 4 这个「半个字」的边界）。
         *
         * 于是 phase=6 的字（width=30）独占单元3+单元4，下一字（width=40）
         * 从单元5 起，不再抢单元4 ⇒ 4 字以上名字右缘不再缺块。
         *
         * 非 buffered（textMode 0/1）仍走原版固定 +64，不受影响。 */

        /* ★★ 2026-11-24 BUG-15/16 定案：up 片写「原版 0x2B 装饰」，不是跳过 ★★
         *
         * 实测 origin（battle_move_anim 20261124T164228 的 058 帧 +
         * EWRAM 0x02000520/0x020006A0 各 6 个 64B 单元）：
         *
         *   up 片 row0-1 = 00 00 00 00   ← 透明，露出血条框上边框
         *   up 片 row2   = 66 66 66 66 ┐
         *   up 片 row3   = 77 77 77 77 │ 血条框底色渐变（屏幕上立体边）
         *   up 片 row4   = 33 33 33 33 │
         *   up 片 row5-7 = 22 22 22 22 ┘
         *   dn 片 row8-15 = 汉字字形
         *
         * 这 32B 就是 GetHealthboxElementGfxPtr(0x2B) 的原样内容
         * （日版 ROM 0x0868F140 实测：00/00/66/77/33/22/22/22），
         * 原版 CpuCopy32 直接搬进缓冲。
         *
         * 两版错误都踩过了，记下来别重走：
         *   ① 从 row0 全刷 bg(0x22) ⇒ row0-4 装饰被覆盖 ⇒ 白底方块（用户 BUG-15）
         *   ② 跳过 row0-5 不写 ⇒ 该 32B 是未初始化的新缓冲，全是 00 ⇒
         *      屏幕上整条装饰变成透明/漏 BG ⇒ 058 帧 y16-17 露出背景（实测）
         *
         * ⇒ 正确做法：**显式写入原版 0x2B 这 32B**，再把字形叠在 row6 起。
         *   这样 row0-1 自然透明、row2-7 自然是渐变，与 origin 逐字节一致。 */
        grid_healthbox_decoration((uint8_t *)(uintptr_t)addr);

        /* ★ 2026-11-25 修：dn 片（addr+32..63，槽 row8-15）必须整片覆盖。
         *
         * 现象：血条名字糊成一团，每个字叠着旧字形残影（放大 10 倍可见）。
         *
         * 根因：上面 grid_healthbox_decoration 只写 up 片（32B）；dn 片
         * 保持 VRAM 里的旧内容。而下面的合并写只在 `col >= phase` 时替换，
         * 没墨的位置（src 的高/低半字节为 0）不覆盖 ⇒ 旧字形墨迹整片留下
         * ⇒ 新旧叠加成重影。
         *
         * 修法：dn 片直接取 p0 的同字节。p0 由 grid_load 按窗口背景色铺底、
         * 再叠本字字形，dn 部分天然是「背景 + 本字墨」的正确内容。
         * up 片不能整片覆盖 —— row0-5 是血条框渐变装饰（66/77/33/22），
         * 只有 row6-7 属字形区，故 up 片保留原有的合并写。 */
        for (i = GRID_PAIR_BYTES * 3u / 8u; i < GRID_PAIR_BYTES; ++i) {
            uint8_t *q = (uint8_t *)(uintptr_t)(addr + i);
            uint8_t src = p0[i];

            /* ★★ 2026-11-26 修「Small 末字右缘缺块」（x8 列 row7 丢失）★★
             *
             * 根因（GDB + EWRAM 快照双重实证）：
             *   名字区每字固定推进 64B，所以「上一字的 p1」和「下一字的 p0」
             *   是**同一个 64B 单元**。下一字渲染时 grid_healthbox_decoration
             *   把整个 up 片（row0..row7）刷成装饰，把上一字 p1 留在
             *   row6/row7 的墨一起冲掉；随后靠 grid_load 的「挑回」补回来。
             *
             *   但挑回的值写进 p0 的 x0..x{phase-1}，而本循环的合并条件
             *   `col >= phase` 恰好把这一段**跳过**，于是挑回白做，
             *   屏幕上表现为「末字右缘缺一块 / 上一字右缘缺笔画」。
             *
             * 实测数据（battle_scent 031 帧，小火龙 species=4 双侧固定）：
             *   单元3（=「龙」的 p1 / 性别的 p0）row6 = 22222222（纯装饰），
             *   而「龙」FINAL 阶段 p1 row6 = 21322222（有墨）⇒ 被装饰冲掉。
             *   逐像素比对：「小」phase=0 90/90、「火」phase=2 90/90、
             *   「龙」phase=4 只有 85/90，丢的正是 sx=5,6（dx=9,10 → p1）。
             *
             * 修法依据：decoration 的 8 个 u32 依次是
             *   row0=0x00 row1=0x00 row2=0x66 row3=0x77
             *   row4=0x33 row5=0x22 row6=0x22 row7=0x22
             * 而本窗口实测 bg=0x22 —— **row5/6/7 的装饰值恰好等于 bg**。
             * 所以对 row6/row7（offset 24..31，即本循环的全部 up 片）
             * 直接整片覆盖是无害的：没墨的地方 p0 就是 bg，与装饰同值。
             *
             * 注意：本循环起点就是 3*64/8 = 24（row6），row0..row5 不在此
             * 循环内，那几行的 66/77/33 真装饰完全不受影响。
             * （2026-11-25 曾误把「p1 的起点」从 24 改成 0 而翻车 —— 那是
             *   另一个循环，动到了 row0..row5 的装饰，与此处无关。） */
            *q = src;
        }

        if (ncols > 1u) {
            uint8_t *q = (uint8_t *)(uintptr_t)(addr + GRID_PAIR_BYTES);

            /* p1 里 dx>=8 的像素 → 下一单元，同样先铺装饰再叠加字形。
             *
             * ⚠ 起点 24（= GRID_PAIR_BYTES*3/8，即 row6）是**刻意**的，
             *   不要改成 0。2026-11-25 试过从 0 起全量合并，结果第 1 字
             *   保真度从 9/10 掉到 1/10 —— 因为 p1 的 row0..row5 与
             *   up 片的血条框装饰（66/77/33/22）冲突，强行叠加会把整块
             *   装饰冲成字形残片，屏幕上一片乱码。
             *
             * 代价：Small 的 x8 列若在 row0..row5 有主墨会丢（实测
             *   「落」x8 的 row7 主墨落在 offset 7 → 被跳过）。但 row7
             *   实际属于 dn 语义区，需要连同下面的 dn 片覆盖一起考虑，
             *   不能只挪这里的起点。 */
            grid_healthbox_decoration(q);

            /* ★★ 2026-11-26 修「Small 末字右缘缺块」（根因已实证）★★
             *
             * 与上面 p0 循环同一根因，这里给出完整证据链：
             *
             * 【现象】固定遇敌造同物种（小火龙 species=4，两侧 ROM 各打一次
             *   补丁 —— 产物 ROM 因文本重定位布局不同，必须分开打）后，
             *   敌名三字逐像素比对：
             *     phase=0「小」90/90 100%
             *     phase=2「火」90/90 100%
             *     phase=4「龙」85/90  94%  ← 只丢 sx=5,6（dx=9,10 → p1）
             *
             * 【根因】名字区每字固定推进 64B，故「上一字 p1」与「下一字 p0」
             *   是同一个单元。下一字的 grid_healthbox_decoration 把 up 片
             *   row0..row7 刷成装饰，冲掉上一字留在 row6/row7 的墨；靠
             *   grid_load 的「挑回」从 VRAM 读回来补。但挑回结果写进 p0 的
             *   x0..x{phase-1} 后，p0 合并的 `col >= phase` 条件把这段跳过，
             *   挑回白做。
             *
             * 【实测佐证】battle_scent 031 帧 EWRAM 快照：
             *   单元3（「龙」p1 / 性别 p0）row6 = 22222222（纯装饰）
             *   而「龙」FINAL 阶段 p1 row6 = 21322222（有墨）⇒ 被装饰冲掉
             *
             * 【修法依据】decoration 8 个 u32 依次为
             *   row0=0x00 row1=0x00 row2=0x66 row3=0x77
             *   row4=0x33 row5=0x22 row6=0x22 row7=0x22
             *   本窗口实测 bg=0x22 —— row5/6/7 装饰值恰等于 bg，
             *   所以对 row6/row7 整片覆盖无害（没墨处 p0 就是 bg）。
             *   本循环起点 3*64/8=24 正是 row6，row0..row5 的 66/77/33
             *   真装饰不在此循环内，完全不受影响。
             *
             * ⚠ 2026-11-25 曾把「本段起点」从 24 改成 0 而翻车（保真度
             *   9/10→1/10），原因是 0 起点会覆盖 row0..row5 的真装饰。
             *   起点 24 保持不动，只改合并语义。 */
            for (i = GRID_PAIR_BYTES * 3u / 8u; i < GRID_PAIR_BYTES; ++i)
                q[i] = p1[i];
        }

        /* ★★ 2026-11-26 A 路线（关键）：指针推进量跟随实际像素宽 ★★
         *
         * 原版死写 +64（=8px），本引擎的 addr 修正只在**本字写入时**把落址
         * 拉到正确单元，但下一字读的还是原版推进的 win[0x20]，于是两边
         * 各算一套、错位累积（实测第5字跳到单元6 而期望单元5）。
         *
         * 正确做法：写入落址与指针推进用**同一套公式**。
         *   addr          = 本窗起点 + (本字 width_px >> 3) * 64
         *   win[0x20]     = 本窗起点 + (下一字 width_px >> 3) * 64
         * 下一字的 width_px = 本字 width_px + 本字 advance，所以推进量
         *   = (本字 width_px + adv) >> 3  -  (本字 width_px >> 3)   个单元
         * 对 adv=10：width 0→10 推进 1 单元；20→30 推进 1；30→40 推进 2
         * （30>>3=3、40>>3=5，因为 40/8=5，跨过 4 这个单元）。
         *
         * 这样 phase=6 的字（width=30）独占单元3+单元4，下一字（width=40）
         * 从单元5 开始，不再抢占单元4 ⇒ 4 字以上名字右缘不再缺块。
         *
         * 非 buffered（textMode 0/1）仍走原版固定 +64，不受影响。 */
        {
            unsigned _w0 = width_px >> 3;
            unsigned _w1 = (width_px + adv_px) >> 3;
            uint32_t _step = (uint32_t)(_w1 - _w0);

            /* ★ 2026-11-26 回归修复：PCS 单字节字符（ASCII 字母/数字/假名）
             * 必须保持原版固定 +64，绝不走变步长。
             *
             * 事故经过：A 路线首版给 grid_draw_pcs 也传了真实 width/adv，
             * 结果 `Lv` 两个字母整个不画、`:12` 左移 7px（用户截图反馈）。
             * 上一版是 `e5ca0b8`，那时 PCS 传的是 0/0 → 兜底成 +64 →
             * `Lv` 正常显示。
             *
             * 原因：PCS 的 advance 恒为 8px（CHS_GLYPH_ADVANCE_JP_PX），
             * 与 8px 单元严格对齐，phase 永为 0 → 天然不需要变步长。
             * 而传进来的 adv_px 对 PCS 是 10（Small 汉字步进），
             * 与 PCS 自身 8px 不符，算出的 _step 把落址推歪。
             *
             * ⇒ 用 pcs_mode 标志（adv_px==0 表示 PCS 路径）强制 +64。 */
            if (adv_px == 0u || _step == 0u)
                _step = 1u;
            win_set_u32(win, WIN_TILE_DATA, addr + GRID_PAIR_BYTES * _step);
        }
    }
    win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t->rel + delta));
}

/* §3 末尾定义（grid_bg 之后），此处前置声明供 grid_load 使用。 */
static void grid_pair_fill(uint8_t *p, uint8_t bg);
static void grid_healthbox_decoration(uint8_t *p);

/* ★ BUG-15：血条名字区 up 片的框体装饰，原版 GetHealthboxElementGfxPtr(0x2B)
 * 的原样 32B（日版 ROM 0x0868F140 实测）：
 *   row0 00000000  ← 透明，露出血条框上边框
 *   row1 00000000
 *   row2 66666666 ┐
 *   row3 77777777 │ 底色渐变（屏幕上立体边）
 *   row4 33333333 │
 *   row5 22222222 │
 *   row6 22222222 │
 *   row7 22222222 ┘
 * 原版把它 CpuCopy32 进名字缓冲的 up 片；我们必须写同样的字节，
 * 不能让该缓冲保持未初始化（全 00 会漏出 BG），也不能刷成单一 bg
 * （会盖掉 6/7/3 渐变，屏幕上是白底方块）。 */
static void grid_healthbox_decoration(uint8_t *p)
{
    static const uint32_t d[8] = {
        0x00000000u, 0x00000000u,
        0x66666666u, 0x77777777u, 0x33333333u,
        0x22222222u, 0x22222222u, 0x22222222u
    };
    uint32_t *q = (uint32_t *)(void *)p;
    unsigned i;
    for (i = 0u; i < 8u; ++i)
        q[i] = d[i];
}

/* 两列一律先铺成「窗口背景色」，不继承 VRAM 里的旧内容。
 *
 * 盒外像素若是读回的日文字库预渲染背景、或游戏别处载入的图形（彩色
 * nibble），会当成字缝里的白块/绿蓝条纹显示（V1 实证）。
 * 只有 phase=4 时第 0 列的左 4px 属于**前一个字**，需把它刚写下的墨迹
 * 挑回来，其余一律是背景色。 */
static void grid_load(TextPrinter *win, GridTarget *t,
                      uint8_t *p0, uint8_t *p1,
                      unsigned ncols, unsigned phase, uint8_t bg,
                      unsigned wpx)
{
    unsigned x, y;
    uint32_t tmp[GRID_PAIR_BYTES / 4u];
    uint8_t *q = (uint8_t *)(void *)tmp;
    uint32_t addr;

    grid_pair_fill(p0, bg);
    grid_pair_fill(p1, bg);
    if (phase == 0u)
        return;

    if (!t->buffered) {
        if (grid_is_tm3(win)) {
            /* tm3：本字左列就在本字自己的 tile（t 与 t+30），不需要查
             * tilemap 反查「上一字迁到哪」——线性落址下上一字必然结束在
             * 本 tile 的左 phase 像素里。 */
            uint16_t t3 = grid_tile_tm3(win, wpx);
            unsigned extra = (ncols > 1u) ? 1u : 0u;

            if ((unsigned)t3 + GRID_TM3_ROW_STRIDE + extra >= GRID_TM3_TILE_LIMIT)
                return;                 /* 越界：不挑回，只保留 bg */
            grid_tm3_load_col(q, t->base, t3);
        } else {
        /* phase>0：左 4px 属上一字右缘；上一字可能已迁离本征，读 tilemap 实指。 */
        const uint8_t *tpl = win_template(win);
        const uint16_t *map;
        uint16_t t0 = (win_u8(win, WIN_TEXTMODE) == 0u)
                    ? grid_tile_linear(win)
                    : grid_tile(win, t->col);
        unsigned ty = grid_cursor_ty(win);
        unsigned hi = (win_u8(win, WIN_TEXTMODE) == 0u)
                    ? GRID_TILE_BITS : GRID_TILE_LIMIT;

        /* BUG-43：摘要「命中」标签被迁到 0x1F0 以上（>= GRID_TILE_LIMIT）。
         * 第二字 phase=4 的挑回必须读回第一字刚写进 0x1F4 的右 4px；
         * 若仍按 0x1F0 上限过滤，tilemap 实指的 0x1F4 会被丢弃，
         * 退回去读自然 tile 0x02B，命字右半就变成别的字。
         * 对战技能页放开 curX3/col4；华丽大赛页（page=3）标签落到
         * 0x230.. 后，第二字在 curX2/3、col3/4，也要放开。 */
        if (grid_is_summary_window(win)
            && ty == 17u
            && ((win_u8(win, WIN_CURSOR_X) == 3u && t->col == 4u)
                || (*(volatile uint8_t *)(uintptr_t)0x0201800Bu == 3u
                    && win_u8(win, WIN_CURSOR_X) >= 2u
                    && win_u8(win, WIN_CURSOR_X) <= 3u
                    && t->col >= 3u && t->col <= 4u)))
            hi = GRID_TILE_BITS;

        if (tpl) {
            map = (const uint16_t *)(const void *)
                (uintptr_t)win_u32(tpl, TPL_TILEMAP);
            if (map && t->col < GRID_TILEMAP_W && ty < GRID_TILEMAP_W) {
                unsigned v = grid_tilemap_entry(map, t->col, ty);
                if (v != 0u && v < hi)
                    t0 = (uint16_t)v;
            }
        }
        if ((unsigned)t0 + 2u * (ncols - 1u) + 2u > hi)
            return;
        addr = t->base + 32u * t0;
        grid_pair_load(q, addr);
        }
    } else {
        /* ★ 2026-11-24 BUG-12：读回也照原版「指针」模型。
         * grid_load 在 grid_emit 之前调用，此时 win[0x20] 仍指向本字单元
         * （emit 末尾才 +64），所以直接读 win[0x20] 就是本字地址。
         * 不能用 base+rel*64 —— 原版落址根本不用 cursorTileX。 */
        addr = win_u32(win, WIN_TILE_DATA);
        grid_pair_load(q, addr);
    }
    /* 挑回本列左 phase 个像素：它们属于**上一个字**的右缘。
     *
     * ★ 2026-11-24：旧代码写死 `x < 4`，因为当时只有 12px（phase 最大 4）。
     *   Small 步进改 10 后 phase 可达 6（10 % 8 = 2，四相 0/2/4/6），
     *   写死 4 会把上一字的第 5~6 像素清掉 —— 那正是「本字左邻的右缘」，
     *   表现为字与字之间缺笔画。改为按 phase 动态挑回，两档字号都正确。 */
    for (y = 0u; y < 16u; ++y) {
        for (x = 0u; x < phase && x < 8u; ++x) {
            uint8_t v = grid_pair_px(q, x, y);
            if (v != 0u && v != bg)
                grid_pair_set(p0, x, y, v);
        }
    }
}

static uint8_t grid_fg(TextPrinter *win)
{
    /* C = win[0x0C]：前景（主墨）。FC 01 可动态改，InitTextPrinter 从
     * tpl[5] 拷入，六场景 DIAG 实测常态 C=1。
     * 反例：开始菜单玩家名一行 C=14（FC 01 0E），旧实现
     *   `FontIsShadowed(fn) ? 1 : tpl[5]`
     * 把动态改色整段吞掉，那 9 个字全被画成 1 —— 正是「继续游戏菜单
     * 颜色不对」的根因。字模里 15 号 nibble 对应 C，见 FONT_12PX_DRAW.md。 */
    return win_u8(win, WIN_COLOR_C);
}

static uint8_t grid_shadow(TextPrinter *win)
{
    /* E = win[0x0E]：阴影。六场景 DIAG 实测恒为 8，tpl[7]=8。
     * origin 预载字模是 {15 背景 / 1 主墨 / 8 阴影} 三色；V1~V5 的
     * ink-only 重映射把 14/15 一律折成 fg，阴影层整片消失，日文假名
     * 与玩家名因此变粗发黑（「1井」）、菜单整体比 origin 暗一档。 */
    return win_u8(win, WIN_COLOR_E);
}

/* 空白像素必须写**窗口背景色索引**，不能写 0（透明）。
 * 依据 FONT_12PX_DRAW.md：原版 CopyGlyph2bppTo4bpp 的映射是
 * 「15→C(主墨) 14→E(阴影) 0→D(背景)」—— 0 被映射成背景色，
 * 预渲染字模整体不透明。写 0 会让文字 tile 透出下层 BG：
 *   V2 实证：对话「欢迎」变黑底（palette0=#000000）；
 *   V1 实证：字缝里露出地图绿/蓝条纹与残留白块。
 * win[0x0D] = backgroundColor（FC 02 可改），InitTextPrinter 从 tpl[6] 拷入。
 *
 * 训练家之眼左侧 tpl@0x081BB7B4（id 0x25）的 tpl[6]=0xF，映成浅粉≠面板粉；
 * 仅该模板返回透明 0。禁止用 .bss 锁：game.ld 无 RAM，bss 落 ROM 读到 0xFF
 * 会变成「全局永远 bg=0」（标题/开始菜单透底回归）。 */
#define TPL_POKENAV_TRAINER_EYE_LEFT  0x081BB7B4u

static uint8_t grid_bg(TextPrinter *win)
{
    const uint8_t *tpl = win_template(win);

    if ((uintptr_t)tpl == TPL_POKENAV_TRAINER_EYE_LEFT)
        return 0u;

    /* textMode 0（战斗对话/主菜单/招式）：用 win[0x0D] = D = 背景色。
     *
     * GDB 实测 origin 侧（battle_menu_audit 20261119T171208）三个战斗窗的
     * 真实配色（只统计「真正打印文字」时的样本）：
     *
     *   对话窗 TB=0x1B8  27 次  色 C/D/E=1/15/8   pal=0
     *   菜单窗 TB=0x190  42 次  色 C/D/E=13/14/15 pal=5
     *   招式窗 TB=0x2C0  18 次  色 C/D/E=13/14/15 pal=5
     *
     * 而「白底」在各自调色板里的索引：
     *   pal0 → 15 是白（idx1/idx5 也白，但 D 取 15）
     *   pal5 → 14 是白（15 是 (213,213,205) 灰！）
     *
     * ⇒ **D 就是背景色**，两个窗各自都对；照搬 tpl[6] 在菜单/招式窗会拿到
     *   15 = 灰，屏幕上就是「菜单项背后一块灰」（用户截图 2026-11-19）。
     *
     * 为什么不影响其他 textMode：图鉴滚动时 FC 会把 win[0x0D] 临时改成 2(红)
     * 画高亮，若拿它铺整列 64B 会把 12px 共享列里前一字的右半染红
     * （VRAM 实证 tile 16B..171 主色 nibble=2）。所以只有 textMode 0 用它，
     * 其余仍认模板背景。 */
    if (win_u8(win, WIN_TEXTMODE) == 0u)
        return win_u8(win, WIN_COLOR_D);

    /* textMode 2（buffered 缓冲直绘）：必须用运行时 win[0x0D]，不能用 tpl[6]。
     *
     * 血条模板 0x081BB40C 的 tpl[6]=0（透明），但运行时字符串以
     * `fc 01 01 fc 02 02` 开头，把 C 设为 1、**D 设为 2**：
     *   GDB 实测 origin 侧 win=0x020231CC：42 次 色C/D/E=1/2/3，
     *   另有 17 次 1/0/3（未设色的短串）。
     * 若这里返回 tpl[6]=0，空格刷成「透明 0」等于没清，BUG-5 修不掉。
     * buffered 窗不写 tilemap、8px 字不跨列共享，所以用 win[0x0D] 安全
     * （没有图鉴那种「共享列被染红」的风险）。 */
    if (win_u8(win, WIN_TEXTMODE) == 2u)
        return win_u8(win, WIN_COLOR_D);

    /* 预载字模的背景是**窗口模板的固定色**，不是当前绘制色。
     * GRID_DIAG 六场景实测：对话/选项/导航/开始菜单 tpl[6]=0xF(白)，
     * 图鉴/背包 tpl[6]=0(透明，露出下层气泡)，且除 FC 临时改色外
     * win[0x0D] 恒等于 tpl[6]。
     * 图鉴滚动时 FC 会把 win[0x0D] 改成 2(红) 画一小段高亮；若拿它铺
     * 整列 64B，会把 12px 共享列里前一个汉字的右半整片染成纯红方块
     * （VRAM 实证：tile 16B..171 主色 nibble=2）。故只认模板背景。 */
    if (tpl)
        return tpl[6];
    return win_u8(win, WIN_COLOR_D);
}

static void grid_pair_fill(uint8_t *p, uint8_t bg)
{
    uint32_t *d = (uint32_t *)(void *)p;
    uint32_t v = (uint32_t)bg * 0x11111111u;
    unsigned i;
    for (i = 0u; i < GRID_PAIR_BYTES / 4u; ++i)
        d[i] = v;
}

/* =====================================================================
 * §4 两个绘制入口
 * ===================================================================== */
/* 按 fontNum 选中文 BDF 字库，并一次性给出该字库的全部绘制参数。
 *
 * 为什么必须分（2026-11-12 实测）：队伍列表 / 战斗名走 fontNum=4（Small），
 * 窗口排版按 8px/格算好，而 Normal 是 12px 墨迹。旧代码无条件用 Normal +
 * 12px 推进，等于把 12px 字硬塞进 8px 格排版里 —— 实机就是名字散架、
 * 笔画错位、并覆盖邻格（party 场景 y96 带 origin 与 translated 差异成片）。
 *
 * fontNum 语义（game.h FontIsShadowed + FontSubTable）：
 *   0/1/2/6 → 1bpp 普通；3/4/5 → shadowed 4bpp。
 *   其中 2/4 是「小字」档（Small 字库，8px 步进），其余用 Normal。
 *   ★ 只有 fontNum=4 会用于队伍/战斗敌我名字；其余界面（对话/菜单/背包）
 *     都是 Normal。这是本项目的既定事实，不要混用两套字库做验收。
 * MIDDLE（大字号）当前没有 fontNum 映射到它，保留常量备用。
 *
 * ★ 2026-11-25：把「字库指针 / 步进 / 墨迹盒 / 双色开关」收敛到一处。
 *
 * dual（双色）现在按**字库指针**判定，不再按 fontNum：
 *   Normal 与 Small 都已整库直嵌美版汉化版官方 bin（见 font.config.json 的
 *   bin_override），两套库每像素都存 15=主墨 / 14=阴影 两级。
 *   旧代码只对 fontNum 2/4 开双色，Normal 直嵌后会把 14 阴影当主墨涂成实心
 *   ⇒ 整个字糊成白块（实测过）。
 */
typedef struct {
    const uint8_t *data;
    unsigned advance;
    unsigned ink_w;
    unsigned ink_h;
    unsigned pad;
    int dual;
} GridFontSel;

static void grid_font_select(uint8_t font_num, GridFontSel *s)
{
    if (font_num == 2u || font_num == 4u) {
        s->data = (const uint8_t *)(uintptr_t)ADDR_FONT_CHS_SMALL;
        s->advance = CHS_GLYPH_ADVANCE_SMALL; /* 8 */
        s->ink_w = CHS_INK_SMALL_W;           /* 8 */
        s->ink_h = CHS_INK_SMALL_H;           /* 10 */
        s->pad = CHS_INK_SMALL_TOP;           /* 6 */
    } else {
        s->data = (const uint8_t *)(uintptr_t)GRID_FONT_NORMAL;
        s->advance = CHS_GLYPH_ADVANCE_PX; /* 12 */
        s->ink_w = GRID_INK_W;             /* 12 */
        s->ink_h = CHS_INK_NORMAL_H;       /* 12 */
        s->pad = CHS_INK_NORMAL_TOP;       /* 2 */
    }
    s->dual = (s->data == (const uint8_t *)(uintptr_t)ADDR_FONT_CHS_SMALL)
           || (s->data == (const uint8_t *)(uintptr_t)ADDR_FONT_CHS_NORMAL);
}

/* 汉字：墨迹按 phase 铺到 1~2 个 tile 列。
 * 盒内像素先清 0 再写墨迹 —— 既去掉重印残留，又天然保留共享列邻字的余量。 */
static void grid_draw_chs(TextPrinter *win, uint16_t gidx, unsigned phase,
                          unsigned width_px, unsigned width_tokens)
{
    GridTarget t;
    uint32_t buf[(2u * GRID_PAIR_BYTES) / 4u];
    uint8_t *p0 = (uint8_t *)(void *)buf;
    uint8_t *p1 = p0 + GRID_PAIR_BYTES;
    unsigned sx, sy, ncols, delta;
    uint8_t fg, bg, sh;
    const uint8_t *g;
    unsigned adv, ink_w, ink_h, pad;
    GridFontSel sel;
    const uint8_t *font;

    grid_font_select(win_u8(win, WIN_FONTNUM_REAL), &sel);
    font = sel.data;
    adv = sel.advance;
    ink_w = sel.ink_w;
    ink_h = sel.ink_h;
    pad = sel.pad;

    /* ncols 按**墨迹宽度**算，不按 advance。
     *
     * 一列 = 8 像素。墨迹从 phase 起占 ink_w 像素，
     * 需要 ceil((phase + ink_w) / 8) 列。
     *   12px（Normal）: ink_w=12，phase 0/4  → 2 列
     *    8px（Small） : ink_w=8，adv=8 ⇒ phase 恒 0 → 1 列  ★
     *
     * ★ Small 现在是 ink_w=8 + adv=8：phase 恒 0、ncols 恒 1，
     *   墨迹 x0..x7 全部落在 p0 内，不会触发第二列的 tile 保护。
     *   旧配置 ink_w=9 + adv=9 时 phase 在 0..7 漂移 ⇒ ncols 恒 2 ⇒
     *   每个字都要占第二列，行尾命中 GRID_TILE_LIMIT 保护后**整字不画**
     *   （= "一行最后一个字右上角缺一块"的真因）。
     */
    ncols = (phase + ink_w + 7u) >> 3; /* 1 或 2 列承载 */
    delta = (phase + adv) >> 3;        /* Small: 恒 1 */
    if (!grid_setup(win, &t) || gidx >= GRID_GLYPH_SLOTS) {
        win_set_u8(win, WIN_CURSOR_TILE_X,
                   (uint8_t)(win_u8(win, WIN_CURSOR_TILE_X) + delta));
        return;
    }
    g = font + (uint32_t)gidx * GRID_GLYPH_BYTES;
    fg = grid_fg(win);
    bg = grid_bg(win);
    sh = grid_shadow(win);
    diag_emit(0u, gidx, phase, win, &t, grid_tile(win, t.col), fg, bg);

    grid_load(win, &t, p0, p1, ncols, phase, bg, width_px);
    /* ★ 2026-11-24 修 BUG-12：字模必须按 pad_top 读，且目标用同一 y。
     *
     * 字库槽 128B = 2 个 tile 列 × 16 行（grid_glyph_px：x>>3 选列、
     * y>>3 选上下半），墨迹不占满整槽 —— 三档 pad_top 不同（game.h）。
     *
     * ★ 2026-11-25 按官方字库逐槽扫描校正（不再是估算值）：
     *   Normal 12×12 @pad2   ← 主墨行 2..12，含阴影到 13（实测 6744/7006 槽）
     *   Middle  9×11 @pad2   ← 无 fontNum 映射，保留备用
     *   Small   8×10 @pad6   ← 主墨行 6..14，含阴影到 15（实测 6647/7168 槽）
     *
     * 旧实现从 y=0 读、从 y=0 写，Small 的墨迹（行 6..14）被当成行 0..8
     * 画出去 —— 整个字上移 6px 跑到可见区外，名字区一片空白。
     * 修法：源索引和目标行都用 `y + pad`，16 行槽足够容纳（6+10=16 ≤ 16）。 */
    {
        /* pad / ink_h / dual 已在上方由 grid_font_select 统一给出，此处不再重复判定。
         *
         * ★ 2026-11-25：双色（15 主墨 / 14 阴影）现在按**字库指针**判（sel.dual），
         * 不再按 fontNum。因为 Normal 与 Small 都已整库直嵌美版汉化版官方 bin，
         * 两套库每像素都是 15/14 两级。
         *
         * 旧代码 `if (grid_glyph_px(...)) 画 fg` 把**任何非 0 值**都画成主墨，
         * 于是官方 bin 的 14 阴影被当主墨涂成实心，整字糊成白块
         * （实测：官方 bin 直嵌后「巨沼怪」变成三个白方块）。
         *
         * 现在：15 → fg（主墨），14 → sh（阴影），0 → 不画。
         * 双色字库**不再程序化补右下阴影**（官方已自带，再补会双重阴影）。
         * 单色字库（Middle 等仍走 BDF 二值化的）保持原行为。
         */
        for (sy = 0u; sy < ink_h; ++sy) {
            unsigned ty = sy + pad;

            if (ty >= 16u)
                break;
            if (!sel.dual) {
                /* 单色字库：程序化补右下阴影（原行为，不变） */
                for (sx = 0u; sx < ink_w; ++sx) {
                    unsigned dx = phase + sx + 1u;
                    uint8_t *p;
                    if (!grid_glyph_px(g, sx, ty) || dx >= ncols * 8u)
                        continue;
                    p = (dx >> 3) ? p1 : p0;
                    if (ty + 1u < 16u)
                        grid_pair_set(p, dx & 7u, ty + 1u, sh);
                }
            }
            for (sx = 0u; sx < ink_w; ++sx) {
                unsigned dx = phase + sx;
                uint8_t px = grid_glyph_px(g, sx, ty);
                uint8_t *p;
                if (!px)
                    continue;
                p = (dx >> 3) ? p1 : p0;
                /* 双色：15 主墨 / 14 阴影；单色：一律主墨 */
                grid_pair_set(p, dx & 7u, ty,
                              (sel.dual && px == 14u) ? sh : fg);
            }
        }
    }
    grid_emit(win, &t, p0, p1, ncols, delta, phase, width_px, width_tokens, adv);
}

/* PCS 单字节：句读 0x36..0x3E 读 CHS Sym（与 Wokann 增益版同构）；
 * 其余从原版 Font 取模展开到栈上 64B（不引用预载日文字库区，
 * 因为 [TB, TB+512) 已被本引擎按屏幕列接管），再按 phase 贴进网格。 */
static int grid_pcs_is_sym(uint8_t glyph)
{
    return glyph >= SYM_GLYPH_BASE
        && (unsigned)(glyph - SYM_GLYPH_BASE) < SYM_GLYPH_COUNT;
}

static void grid_draw_pcs(TextPrinter *win, uint8_t glyph, unsigned phase,
                          unsigned width_px)
{
    GridTarget t;
    uint32_t tmp[GRID_PAIR_BYTES / 4u];
    uint32_t buf[(2u * GRID_PAIR_BYTES) / 4u];
    uint8_t *gp = (uint8_t *)(void *)tmp;
    uint8_t *p0 = (uint8_t *)(void *)buf;
    uint8_t *p1 = p0 + GRID_PAIR_BYTES;
    uint8_t *up = 0;
    uint8_t *lo = 0;
    uint8_t fn;
    uint8_t fg, bg, sh;
    int shadowed;
    int from_sym;
    unsigned sx, sy, ncols, delta;

    ncols = (phase + CHS_GLYPH_ADVANCE_JP_PX + 7u) >> 3;  /* 1 或 2 */
    delta = (phase + CHS_GLYPH_ADVANCE_JP_PX) >> 3;       /* 恒为 1 */
    /* 菜单光标 ▶(0xEF) **就是普通 PCS 字模**：ROM 实证 font3 0xEF 的
     * upper/lower 是三角墨迹，font0 0xEF 的 lower 是 `00 60 70 78 7c
     * 78 70 60`。origin 开始菜单把它画在 BG tile 0x128（三色预渲染）。
     * V1~V5 却特判成「固定 tile 对 0x1F0/0x1F1」并只写 tilemap，而
     * 0x1F0/0x1F1 在新引擎里从未被写入内容（VRAM 实测全 0）→ 光标整块
     * 消失。删掉特判，与其它 PCS 一样取字模展开即可。
     *
     * ★ 0x01..0x1F 绝不能再当控制码吞掉（2026-11-12 实测定案）：
     * 日版 PCS 这个区段是正常假名（`0x0A` = こ）。旧代码 `if (glyph < 0x20)
     * return;` 把它们整个跳过不画，那一格保留上次打印的残留内容 ——
     * 继续游戏菜单「55 こ」「5 こ」的计数词正是 0x0A，屏幕上就显示成
     * 箭头/ザ 等残影（用户点名的「个→箭头、只→箭头」）。
     * 官方 PrintGlyph_TextMode1 @0x0800360C 反汇编：对任何 glyph 都直接
     * 调 FontSubTable[fontNum](win,glyph) 再 cursorTileX+=1，没有任何
     * 低码位特判。这里照官方行为走，让 0x01..0x1F 正常取字模。
     * 只有 0x00（空格）保持「只推进不重绘」，与官方空白 tile 语义一致。
     * 图鉴分类行的问号擦除改在 UnusedPrintMonName 侧处理，禁止在此对
     * 0x00 整格铺背景（会削 12px 共享列 → 列表 № 与名字之间残笔）。 */
    if (glyph == 0x00u) {
        /* 空格：推进一格，textMode 0 同步 TILE_OFFSET（见下）。
         *
         * ★ textMode 2（buffered 缓冲直绘）必须**真的把这一格刷成背景**，
         * 不能只推进游标 —— BUG-5「HP 显示 377/115」的根因就在这里。
         *
         * GDB 实测 origin 侧（battle_menu_audit 20261119T180131，win=0x020231CC
         * textMode=2 fontNum=4，字节流逐字采样）：
         *
         *   第 1 串：fc 01 01 fc 02 02 a4 a7 ff     ← 等级「36」(a4=3, a7=6)
         *   第 2 串：fc 01 01 fc 02 02 00 a8 a8 ff  ← HP「 77」(00=空格, a8=7)
         *
         * 两串写进**同一块缓冲的同一段位置**。第 2 串首字符是空格 0x00，
         * 旧实现只把 cursorTileX +1、不重绘那一格 ⇒ 第 1 串等级的首位
         * 字模留在原地：Lv10 残留「1」→ HP 显示 126；Lv36 残留「3」→ 377。
         * 用户实机截图 2026-11-19 18:34 两张图正好对应这两种情况。
         *
         * 为什么这里可以整格铺背景、而 12px 汉字窗不行：
         * buffered 窗 fontNum=4 是 8px 单列字（GRID_PAIR_BYTES=64 但只占 1 列），
         * 不存在 12px 跨列共享左 4px 的问题；且 buffered 不写 tilemap，
         * 只改缓冲字节，不会削掉邻字。12px 的约束见 grid_load 注释。 */
        if (grid_is_buffered(win)) {
            grid_fill_blank_cell(win);
            return;
        }
        /* BUG-43：摘要「威力/命中」数字窗的前导空格必须真的清掉旧数字。
         * 这类串是 `00 A8 A6 FF`（100 → " 75"），原版空格会 DrawSpace
         * 擦格；我们的非 buffered 空格过去只推进，留下前导 1 → 175/190。
         * 只对摘要数字窗模板 0x081BB5BC 生效，不动普通 12px 文字窗。 */
        if (grid_is_summary_number_window(win)) {
            grid_clear_current_cell(win);
            win_set_u8(win, WIN_CURSOR_TILE_X,
                       (uint8_t)(win_u8(win, WIN_CURSOR_TILE_X) + 1u));
            return;
        }
        win_set_u8(win, WIN_CURSOR_TILE_X,
                   (uint8_t)(win_u8(win, WIN_CURSOR_TILE_X) + 1u));
        /* textMode 0 直写：空格也占一格，TILE_OFFSET 必须同步 +2。
         * origin 实证（菜单窗第 2 行 x23=0x1AA、x25=0x1AE，中间 0x1AC
         * 无人引用）—— 那正是空格消耗掉的编号。不推进的话后一字会落回
         * 前字的 tile（实测 x23/x25 同指 0x1A4，两字叠出残字）。 */
        if (win_u8(win, WIN_TEXTMODE) == 0u)
            win_set_u16(win, WIN_TILE_OFFSET,
                        (uint16_t)(win_u16(win, WIN_TILE_OFFSET) + 2u));
        /* tm3：空格同样是 8px 字位，像素游标必须 +8，否则后续中文左移。 */
        if (grid_is_tm3(win)) {
            unsigned wpx = grid_tm3_wpx(win) + CHS_GLYPH_ADVANCE_JP_PX;

            grid_tm3_wpx_set(win, wpx);
            win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(wpx >> 3));
        }
        return;
    }
    if (!grid_setup(win, &t)) {
        win_set_u8(win, WIN_CURSOR_TILE_X,
                   (uint8_t)(win_u8(win, WIN_CURSOR_TILE_X) + delta));
        return;
    }
    fn = win_u8(win, WIN_FONTNUM_REAL);
    fg = grid_fg(win);
    bg = grid_bg(win);
    sh = grid_shadow(win);
    from_sym = grid_pcs_is_sym(glyph);
    if (from_sym) {
        /* Sym：8×16 4bpp 连续 64B（上 32 + 下 32），墨迹 nibble=15。
         * 与 Font3 阴影字模不同，无 14 号阴影层 → 按非 shadowed 重映射。 */
        const uint8_t *sym = (const uint8_t *)(uintptr_t)(
            ADDR_FONT_CHS_SYM
            + (uint32_t)(glyph - SYM_GLYPH_BASE) * GRID_PAIR_BYTES);
        shadowed = 0;
        grid_copy32(gp, sym);
        grid_copy32(gp + 32u, sym + 32u);
    } else {
        shadowed = FontIsShadowed(fn);
        GetGlyphTilePointers_Origin(fn, glyph, &up, &lo);
        if (!up || !lo) {
            if (grid_is_tm3(win)) {
                unsigned wpx = width_px + CHS_GLYPH_ADVANCE_JP_PX;

                grid_tm3_wpx_set(win, wpx);
                win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(wpx >> 3));
            } else {
                win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t.rel + delta));
            }
            return;
        }
        if (shadowed) {
            /* font3/4/5：32B/tile 的 4bpp-index 字模，nibble 语义
             *   0 = 背景(D) / 14 = 阴影(E) / 15 = 主墨(C)  ← FONT_12PX_DRAW.md
             * 原样保留，交给下面的三色重映射，绝不 ink-only 归一。 */
            grid_copy32(gp, up);
            grid_copy32(gp + 32u, lo);
        } else {
            /* font0/1/2/6：1bpp 8B/tile，原版展开函数 r2=「1 时色」r3=「0 时色」。
             * 传 (1,0) 只作墨迹标记，颜色由重映射统一决定。 */
            CopyGlyph1bppTo4bpp_Origin(up, gp, 1u, 0u);
            CopyGlyph1bppTo4bpp_Origin(lo, gp + 32u, 1u, 0u);
        }
    }
    /* 空白/填充字形：原版 tm1 只把表项指到预载的空白 tile，**不重绘 VRAM**。
     * 本引擎若照常整列铺背景，会把 phase=4 共享列里前一个 12px 汉字的
     * 右半擦掉 —— 图鉴滚动时游戏会在名字后面补打 0x20/0x80 填充字，
     * 实证把「妙蛙种子」后两字削成残笔。无墨迹 ⇒ 只推进游标。 */
    {
        unsigned i;
        int blank = 1;
        for (i = 0u; i < GRID_PAIR_BYTES; ++i) {
            uint8_t byte = gp[i];
            if ((byte & 0x0Fu) != 0u || (byte >> 4) != 0u) {
                blank = 0;
                break;
            }
        }
        if (blank) {
            if (grid_is_tm3(win)) {
                unsigned wpx = width_px + CHS_GLYPH_ADVANCE_JP_PX;

                grid_tm3_wpx_set(win, wpx);
                win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(wpx >> 3));
            } else {
                win_set_u8(win, WIN_CURSOR_TILE_X, (uint8_t)(t.rel + delta));
            }
            return;
        }
    }
    diag_emit(1u, glyph, phase, win, &t, grid_tile(win, t.col), fg, bg);

    grid_load(win, &t, p0, p1, ncols, phase, bg, width_px);
    for (sy = 0u; sy < 16u; ++sy) {
        for (sx = 0u; sx < 8u; ++sx) {
            unsigned dx = phase + sx;
            uint8_t *p = (dx >> 3) ? p1 : p0;
            uint8_t v = grid_pair_px(gp, sx, sy);
            /* origin 预载字模是 {15 背景 / C 主墨 / E 阴影} 三色：
             *   options  pal9  → 15 白 / 1 橙黄 / 8 深橙
             *   start_menu pal15 → 15 白 / 1 深灰 / 8 浅米
             * V1~V5 的 ink-only `v ? fg : bg` 把阴影 14 也折成主墨，
             * 笔画膨胀粘连（玩家名「ユウキ」糊成粗黑「1井」），且整片
             * 阴影丢失让菜单比 origin 暗一档。按 nibble 语义精确还原：
             *   0 → 窗口背景(tpl[6])；14 → E；其余(15/1) → C。
             * 字模里绝不会出现调色板彩色 nibble，故不会重现 V1 的
             * 蓝绿方块。 */
            uint8_t nv = (v == 0u) ? bg
                       : ((shadowed && v == 14u) ? sh : fg);
            grid_pair_set(p, dx & 7u, sy, nv);
        }
    }
    /* ★ adv_px 传 0：PCS 走原版固定 +64（见 grid_emit 内的回归说明）。
     * none 也不要传真实 adv —— 那会让 Lv 等 ASCII 字符落址错位。
     *
     * ★ 2026-12-02 BUG-23 修正：但 **width_px 必须传真实 _pw**。
     *   旧实现写 0，tm3 线性落址用 (width_px>>3) 当列号 ⇒ 每个 PCS 字都
     *   落到行首列 c0=0，把本行第一格覆盖成后面才出现的标点/数字。
     *   DIAG 实证（run 20261202T223759）：上一提示串行尾 `？` 的
     *   engine cursor=rel 7，却按 c0=0 写 tile 0x205，正好踩掉随后
     *   「进」所在的格 —— 屏幕上就是行首两字残缺。
     *   adv_px 仍为 0 不影响 buffered 的 +64（_step 会兜底成 1）。 */
    grid_emit(win, &t, p0, p1, ncols, delta, phase, width_px, 0u, 0u);
}

/* =====================================================================
 * §5 流宽度（导出给 MapNamePopup_hook.c 做居中；协议一致）
 * ===================================================================== */
uint32_t GetStringWidth(const uint8_t *buf, uint32_t max_bytes)
{
    uint32_t w = 0u;
    uint32_t i = 0u;

    if (!buf)
        return 0u;
    while (i < max_bytes && buf[i] != 0xFFu) {
        if (buf[i] == 0xF7u && i + 3u < max_bytes && buf[i + 1u] == 0u) {
            w += CHS_GLYPH_ADVANCE_PX;
            i += 4u;
        } else if (buf[i] >= PCS_CTRL_BASE) {
            i += 1u;
        } else {
            w += CHS_GLYPH_ADVANCE_JP_PX;
            i += 1u;
        }
    }
    return w;
}

/* =====================================================================
 * §6 控制码状态机（原版语义，绘制部分不涉及）
 * ===================================================================== */
typedef void (*axv_fn1)(uint32_t);
typedef void (*axv_win_fn)(TextPrinter *);

static void grid_down_arrow(TextPrinter *win)
{
    win_set_u16(win, WIN_DOWN_ARROW_COUNTER, 0u);
    ((axv_win_fn)(ADDR_DRAW_INITIAL_DOWN_ARROW_BODY | 1u))(win);
}

static int grid_ext_ctrl(TextPrinter *win, const uint8_t *text, uint16_t next)
{
    uint8_t type = text[next];
    uint16_t p = (uint16_t)(next + 1u);

    switch (type) {
    case FC_FG:
        win_set_u8(win, WIN_COLOR_C, text[p]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 2;
    case FC_BG:
        win_set_u8(win, WIN_COLOR_D, text[p]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 2;
    case FC_SHADOW:
        win_set_u8(win, WIN_COLOR_E, text[p]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 2;
    case FC_ALLCOLORS:
        win_set_u8(win, WIN_COLOR_C, text[p]);
        win_set_u8(win, WIN_COLOR_D, text[p + 1u]);
        win_set_u8(win, WIN_COLOR_E, text[p + 2u]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 3u));
        return 2;
    case FC_PALETTE:
        win_set_u8(win, WIN_PALETTE, text[p]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 2;
    case FC_FONT:
        win_set_u8(win, WIN_FONTNUM_REAL, text[p]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 2;
    case FC_DEFAULTFONT: {
        const uint8_t *tpl = win_template(win);
        win_set_u8(win, WIN_FONTNUM_REAL, tpl ? tpl[TPL_DEFAULT_FONT] : 0u);
        win_set_u16(win, WIN_TEXT_INDEX, p);
        return 2;
    }
    case FC_PAUSE:
        win_set_u8(win, WIN_DELAY, text[p]);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        win_set_u16(win, WIN_STATE, AXV_STATE_PAUSE);
        return 2;
    case FC_WAITBUTTON:
        win_set_u16(win, WIN_TEXT_INDEX, p);
        win_set_u16(win, WIN_STATE, AXV_STATE_WAIT_BUTTON);
        return 2;
    case FC_WAITSOUND:
        win_set_u16(win, WIN_TEXT_INDEX, p);
        win_set_u16(win, WIN_STATE, AXV_STATE_WAIT_SOUND);
        return 2;
    case FC_PLAYBGM:
        ((axv_fn1)(ADDR_PLAY_BGM | 1u))(
            (uint32_t)text[p] | ((uint32_t)text[p + 1u] << 8));
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 2u));
        return 2;
    case FC_PLAYSE:
        ((axv_fn1)(ADDR_PLAY_SE | 1u))(
            (uint32_t)text[p] | ((uint32_t)text[p + 1u] << 8));
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 2u));
        return 2;
    case FC_ESCAPE:
        win_set_u16(win, WIN_TEXT_INDEX, p);
        return 1;
    case FC_SHIFT_TILE_X:
        win_set_u8(win, WIN_CURSOR_TILE_X,
                   (uint8_t)(win_u8(win, WIN_CURSOR_TILE_X) + text[p]));
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 1;
    case FC_SHIFT_TILE_Y:
        win_set_u8(win, WIN_CURSOR_TILE_Y,
                   (uint8_t)(win_u8(win, WIN_CURSOR_TILE_Y) + text[p]));
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 1;
    case FC_CLEARWINDOW:
        /* AXVJ 实测 0x10 为 2 字节参数字符（非清窗）；原调 Text_Clear_Window
         * 只是误判。这里仅跳过 2 个参数字节，避免残留被当字形渲染。 */
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 2u));
        return 2;
    case 0x11u:
    case 0x12u:
    case 0x13u:
    case 0x14u:
        /* 原版 0x11..0x14 是带 1 个参数字节的控制码（0x13 = ALIGN）。
         * 血条名字串末尾的 FC 13 37 就走这里；以前 default 把参数
         * 0x37 当成普通字形，会在性别后面多画一格/一条线。
         * 对齐语义（width = max(width, arg)）本引擎不实现，跳过即可。 */
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(p + 1u));
        return 2;
    default:
        win_set_u16(win, WIN_TEXT_INDEX, p);
        return 2;
    }
}

static int grid_control(TextPrinter *win, uint8_t c, uint16_t next)
{
    switch (c) {
    case 0xFA:
        grid_down_arrow(win);
        win_set_u16(win, WIN_STATE, AXV_STATE_WAIT_SCROLL);
        return 2;
    case 0xFB:
        grid_down_arrow(win);
        win_set_u16(win, WIN_STATE, AXV_STATE_WAIT_CLEAR);
        /* 翻页后光标复位到文本区首行：本行像素游标归零（BUG-25）。 */
        if (grid_is_tm3(win))
            grid_tm3_wpx_set(win, 0u);
        return 2;
    case 0xFC: {
        const uint8_t *text =
            (const uint8_t *)(uintptr_t)win_u32(win, WIN_TEXT_PTR);
        return grid_ext_ctrl(win, text, next);
    }
    case 0xFD:
        win_set_u16(win, WIN_STATE, AXV_STATE_PLACEHOLDER);
        return 2;
    case 0xFE:
        /* BUG-11：换行前把本行剩余列的表项清成空白 tile。
         * 必须在设置 STATE 之前清 —— 换行后 cursorY 会移动，
         * grid_cursor_ty 就指向下一行了。
         * ⚠ 只在 0xFE 清，绝不在 0xFF 清：菜单类是「一项一次独立打印」，
         *   每项都以 0xFF 结束且光标已回到行首，在 0xFF 清会把整行菜单
         *   抹掉（2026-11-23 实测：开始菜单 8 项全消失）。带 0xFE 的
         *   多行文本才是本函数要处理的场景。 */
        grid_clear_row_tail(win, (uint16_t)(next - 1u));
        win_set_u16(win, WIN_STATE, AXV_STATE_NEWLINE);
        /* 换行：下一行的像素游标从 0 起算（BUG-25）。 */
        if (grid_is_tm3(win))
            grid_tm3_wpx_set(win, 0u);
        return 2;
    case 0xFF:
        win_set_u16(win, WIN_STATE, AXV_STATE_END);
        return 0;
    default:
        return 1;
    }
}

/* =====================================================================
 * §7 唯一导出
 * ===================================================================== */
int PrintNextChar_Hook(TextPrinter *win)
{
    uint16_t index;
    const uint8_t *text;
    const uint8_t *p;
    uint8_t c;
    uint16_t gidx;

    if (!win)
        return 0;
    index = win_u16(win, WIN_TEXT_INDEX);
    text  = (const uint8_t *)(uintptr_t)win_u32(win, WIN_TEXT_PTR);
    if (!text)
        return 0;
    /* 预设名显示层（2026-12-03 定案）：原表/指针保持日文，列表屏直接打印
     * 原区日文串时，index==0 换成 pin 区中文串（0x09FE0000 起）。
     * 只认已登记的表项地址，其余串与其余预设名仍走原有 relocate 通路；
     * 写档不经过本函数，SaveBlock2 永远保存日文。 */
    if (index == 0u) {
        extern const uint8_t *TrainerName_ForDisplayAddr(const uint8_t *);
        extern const uint8_t *TrainerName_ForDisplayText(const uint8_t *);
        extern int TrainerName_RewriteInPlace(uint8_t *);
        const uint8_t *mapped = TrainerName_ForDisplayAddr(text);
        if (!mapped)
            /* 整段就是一个日文名（分段打印的名字段，可能在 IWRAM 栈）：
             * 只换指针，不动原缓冲。 */
            mapped = TrainerName_ForDisplayText(text);
        if (!mapped)
            /* 名字夹在串中间：仅 EWRAM 的串原地改写（IWRAM 栈不碰）。 */
            TrainerName_RewriteInPlace((uint8_t *)(uintptr_t)text);
        if (mapped) {
            /* 必须写回 WIN_TEXT_PTR：后续码位的 index 仍按原串累加，
             * 只换临时指针的话第二个字（index=4）会又读回原日文串 → 只剩首字。 */
            win_set_u32(win, WIN_TEXT_PTR, (uint32_t)(uintptr_t)mapped);
            text = mapped;
        }
    }
    p = text + index;
    c = *p;

    if (index == 0u)
        grid_clear_summary_label_cells(win);

    /* BUG-19：消息框 = 左对齐(cursorX<10) 且位于屏幕下半(ty>=15)。
     * 左上的「取出/寄存」菜单虽也左对齐但 ty 小 → 排除；开始菜单右置(cursorX≈23) → 排除。
     * BUG-27：背包列表窗同样「curX=1 / ty=16」符合上面两条 → 会被误清，
     * 底行每次新串(index==0)都把上面几行 arena 表项抹成空白。列表窗不是消息框，
     * 按模板排除。 */
    if (index == 0u && !grid_is_buffered(win)
        && !grid_is_bag_list(win)
        && !grid_is_summary_window(win)
        && win_u8(win, WIN_CURSOR_X) < 10u
        && grid_cursor_ty(win) >= 15u) {
        grid_clear_msgbox_area(win, grid_cursor_ty(win), 4u);
    }
    /* BUG-21：同一条字符串靠 0xFB 分页，引擎分页时只清原版字库、
     * 不清我们的 arena。分页后光标会复位到文本区首行（curTX==0），
     * 在打印本页第一个字之前把上一页留下的 arena 表项清掉。
     * index==0 已由上面的 BUG-19 分支处理，这里只管后续页。 */
    else if (index != 0u && !grid_is_buffered(win)
             && !grid_is_summary_window(win)
             && win_u8(win, WIN_CURSOR_X) < 10u
             && win_u8(win, WIN_CURSOR_TILE_X) == 0u
             && grid_cursor_ty(win) >= 15u) {
        grid_clear_page_start(win);
    }

    /* BUG-25：tm3 新串首字（index==0 且仍在行首）→ 像素游标归零。
     * 引擎在行中内联名字时也会把 textIndex 复位成 0，但那时 curTX>0，
     * 不能清零，否则名字会画回行首。 */
    if (grid_is_tm3(win) && index == 0u
        && win_u8(win, WIN_CURSOR_TILE_X) == 0u) {
        grid_tm3_wpx_set(win, 0u);
    }

    /* 复刻原版「读一字节、index+1」；后续分支一律设置最终值，不累加。 */
    win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(index + 1u));

    /* ★ 控制码必须先于任何流位置判断：EWRAM/IWRAM 动态串里的 0xFF
     * 若被吞掉，WIN_STATE 到不了 END → RenderText 无限调用 → 输入停摆。 */
    if (c >= PCS_CTRL_BASE) {
        diag_ctrl(2u, c, index);
        return grid_control(win, c, (uint16_t)(index + 1u));
    }

    /* 中文编码：全局唯一 `F7 00 hi lo`。
     * 产物里出现 F9 就是流水线的 bug，应在生成端修，不在这里加分支。 */
    if (c == 0xF7u && p[1] == 0u) {
        unsigned _adv = (win_u8(win, WIN_FONTNUM_REAL) == 2u
                         || win_u8(win, WIN_FONTNUM_REAL) == 4u)
                        ? CHS_GLYPH_ADVANCE_SMALL : CHS_GLYPH_ADVANCE_PX;
        unsigned _tok = 0u;
        unsigned _wpx;

        /* tm3：w_px 取**真实像素游标**（每字按实际步进累加，见
         * grid_tm3_wpx）。字符串反推会对 FD 玩家名占位符少算 16px，
         * 使后续中文整体左移、盖掉名字 —— BUG-25 根因。 */
        if (grid_is_tm3(win))
            _wpx = (index == 0u && win_u8(win, WIN_CURSOR_TILE_X) == 0u)
                 ? 0u : grid_tm3_wpx(win);
        else
            _wpx = grid_width_adv(text, index, _adv, &_tok);

        gidx = (uint16_t)(GRID_LEAD_ADJUST(p[2]) * 256u + (unsigned)p[3]);
        grid_draw_chs(win, gidx, _wpx & 7u, _wpx, _tok);
        win_set_u16(win, WIN_TEXT_INDEX, (uint16_t)(index + 4u));
        return 1;
    }

    {
        unsigned _padv = (win_u8(win, WIN_FONTNUM_REAL) == 2u
                          || win_u8(win, WIN_FONTNUM_REAL) == 4u)
                         ? CHS_GLYPH_ADVANCE_SMALL : CHS_GLYPH_ADVANCE_PX;
        unsigned _pw;

        if (grid_is_tm3(win))
            _pw = (index == 0u && win_u8(win, WIN_CURSOR_TILE_X) == 0u)
                ? 0u : grid_tm3_wpx(win);
        else
            _pw = grid_width_adv(text, index, _padv, 0);

        /* BUG-39 V2：5 字名（10px 宽度 > 48）时，性别自然落在 x=50，
         * 会跨 cell6/cell7。这里把它圆整到 cell6 起点 x=48：
         * 5 字名最后一笔在 x48 结束，性别 48..56 正好占满 cell6，
         * 不再跨格；主路径再把 cell6 的 dn 片移到原 Lv 格。 */
        if (c >= 0x20u && _pw > 48u && grid_healthbox_name_overflow(win))
            _pw = 48u;

        grid_draw_pcs(win, c, _pw & 7u, _pw);
    }
    return 1;
}
