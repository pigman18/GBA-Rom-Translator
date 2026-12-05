/*
 * PartyMenuDoPrintMonNickname_hook.c — 队伍界面宝可梦名改查中文表（BUG-13）
 *
 * ═══ 权威依据：pokeruby 源码 ═══
 * tools/pokeruby/src/party_menu.c:2567
 *   void PartyMenuDoPrintMonNickname(u8 monIndex, int b, const u8 *nameBuffer)
 *   { CpuFastFill(0, gTileBufferPtr, 0x400);
 *     Text_InitWindow8004E3C(&gWindowTemplate_81E6CAC, gTileBufferPtr, nameBuffer);
 *     CpuFastCopy(gTileBufferPtr, OBJ_VRAM1 + (monIndex * 0x400), 0x200); }
 * tools/pokeruby/src/text.c:3717
 *   Text_InitWindow8004E3C(tpl, tileData, const u8 *text)  ← text 是 const
 *
 * ═══ AXVJ 地址（GDB 实测）═══
 *   PartyMenuDoPrintMonNickname = 0x0806B288
 *   入口实测 12 次（6 只 × 2 次重绘）：
 *     r0 = monIndex (0..5), r1 = 0, r2 = nameBuffer(0x03007DC8)
 *   0x0806B2AA 处 r2=0x03007DC8 经 adds r1,r2,#0 传给 Text_InitWindow
 *
 * ═══ 设计：零副作用 ═══
 * 只用 r2 指向的 nameBuffer 内容反查，不调 GetMonData、不改 r0/r1。
 *
 * ═══ 为什么长度不成问题 ═══
 * Text_InitWindow8004E3C 的 text 是 const，只存进 win->text，
 * 之后由 PrintNextChar 逐字节解析 —— 而文本引擎已被 PrintNextChar_hook.c
 * 整体接管，按 F7 00 hi lo 解析，与源缓冲大小无关
 * ⇒ 换成 ROM 中文表条目后完全绕过 nameBuffer[12] 限制，
 *   4~5 字名也能完整显示（用户 2026-11-23 明确指示）。
 *
 * ═══ 存档 ═══
 * 完全不碰 nickname → 串回日版不乱码（与 P10/P12 同一原则）。
 *
 * ═══ 已证伪的旧路线（别再走）═══
 * ① hook 0x0803B11C（日文表 species*6）：GDB 命中 0 次。
 * ② PrintNextChar 字符流换源：WIN_STATE 到不了 END → 输入回调停摆。
 * ③ Text_InitWindow(0x08002C68) 入口：通用函数每场景 160 次 → 开始菜单卡死。
 * ④ 让 GetMonNickname 返回中文指针：调用者忽略返回值（实测）。
 * ⑤ 在 0x0806B2E4 改 r2：停摆。
 * ⑥ 本函数里调 GetMonData 算 species：队伍界面全黑。
 */
#include <stdint.h>

#define JP_SPECIES_TABLE   0x081CA354u
#define CN_SPECIES_TABLE   0x089CA354u
#define SPECIES_COUNT      412u
#define JP_NAME_STRIDE     6u
#define CN_NAME_STRIDE     24u

/* 统一取名：委托 common/MonName.c 的只读反查（CN 表 = 0x089CA354）。
 * 保持旧符号名 PartyName_LookupJp，供 PartyMenuDoPrintMonNickname_entry.s 引用。 */
extern uint32_t MonName_ReverseLookupJp(const uint8_t *p);

uint32_t PartyName_LookupJp(const uint8_t *p)
{
    return MonName_ReverseLookupJp(p);
}

/* 队伍名字起点动态右对齐（2026-12-05）
 *
 * x 是表 0x0835034C 给出的原起点（tile，8px）：
 *   x==16：右列行 1..5，名字可见区为 tx16..tx23 内沿 = 56px；
 *   x==5 ：左面板首只（双打左栏同起点），名字区约 68px。
 * 宽度按实际字形计：中文 F7 00 hi lo = 12px，日文/ASCII 单字节 = 8px。
 * 不超宽 → 原样返回（2/3/4 字中文名、原版日文/英文名都不动）；
 * 超宽 → 左移最少 tile，让名字右端刚好落进可见区
 * （5 字中文 60px 超 56px → 左移 1 tile）。
 */
uint32_t PartyName_AdjustX(uint32_t x, const uint8_t *text)
{
    uint32_t len = 0;
    uint32_t need = 0;
    uint32_t avail, shift;
    const uint8_t *p = text;

    if (p == 0)
        return x;

    while (*p != 0xFF && len < 16)
    {
        if (*p == 0xF7)
        {
            p += 4;             /* F7 00 hi lo = 一个汉字 */
            need += 12;
        }
        else
        {
            p += 1;             /* 日文/ASCII 单字节 = 8px */
            need += 8;
        }
        len++;
    }

    if (x == 16)
        avail = 56;
    else if (x == 5)
        avail = 68;
    else
        return x;               /* 双打/连机其他起点不动 */

    if (need <= avail)
        return x;

    shift = (need - avail + 7u) / 8u;
    if (shift >= x)
        return 0;
    return x - shift;
}
