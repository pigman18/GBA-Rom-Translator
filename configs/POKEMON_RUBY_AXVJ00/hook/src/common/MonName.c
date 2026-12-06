/* MonName.c — 宝可梦名字「统一」取名逻辑（只读，绝不写回存档）
 *
 * 数据：
 *   日文原名表 0x081CA354（stride 6，count 412）—— 原版、不动。
 *   中文译名表 0x089CA354（stride 24，count 412，F7 00 hi lo … FF）
 *               = 日版地址 0x081CA354 + 8MB，落在 origin 8MB 之后的扩容空闲区。
 *
 * 语义（用户定）：昵称与原名对得上（未改名）→ 中文名；否则 → 昵称。
 *
 * 两个入口：
 *   MonName_ForDisplay(species, nickname)  —— 有 species id（从 mon 取），
 *       比较 nickname 与日文原名，相等返回中文表条目，否则返回 nickname。
 *   MonName_ReverseLookupJp(name)          —— 只有名字串（如队伍界面 nameBuffer），
 *       在日文表里反查；命中返回中文表条目，否则返回 0。
 *
 * 铁律：本文件只读，绝不调用任何 Set/写回；存档昵称永远保持日文。
 */
#include <stdint.h>

#define JP_TABLE  0x081CA354u
#define CN_TABLE  0x089CA354u
#define NAME_COUNT 412u
#define JP_STRIDE  6u
#define CN_STRIDE  24u

/* 蛋 = charmap 0x02EE，串在 party hooks_origin.s 的 0x081B5100。
 * 中文「蛋」= F7 00 02 EE FF。反查时对 タマゴ(60 6f 8b ff) 特判返回它。 */
#define EGG_NAME_ADDR 0x081B5100u

/* 逐字节比较两串，直到 FF（含 FF 也算相等）。safe_n 上限防越界。 */
static int MonName_EqUntilFF(const uint8_t *a, const uint8_t *b)
{
    unsigned i = 0u;
    if (!a || !b)
        return 0;
    for (;;) {
        if (a[i] != b[i])
            return 0;
        if (a[i] == 0xFFu)
            return 1;
        ++i;
        if (i >= 32u)
            return 0;
    }
}

/* 蛋的昵称固定是 タマゴ(60 6F 8B FF)；蛋 species=0，原名表查不到，
 * 必须在 species 分支之前直接换成 party hooks_origin.s 的「蛋」串。
 * 只返回指针，不写回存档；调用方按 FF 拷贝，长度安全。 */
static int MonName_IsEggNick(const uint8_t *p)
{
    return p && p[0] == 0x60u && p[1] == 0x6Fu && p[2] == 0x8Bu && p[3] == 0xFFu;
}

/* 有 species id 时的显示名：未改名→中文，否则→昵称。返回指针。 */
const uint8_t *MonName_ForDisplay(uint16_t species, const uint8_t *nickname)
{
    if (MonName_IsEggNick(nickname))
        return (const uint8_t *)(uintptr_t)EGG_NAME_ADDR;
    if (species >= 1u && species < NAME_COUNT) {
        const uint8_t *jp = (const uint8_t *)(JP_TABLE + species * JP_STRIDE);
        if (nickname == 0)
            return (const uint8_t *)(CN_TABLE + species * CN_STRIDE);
        if (MonName_EqUntilFF(nickname, jp))
            return (const uint8_t *)(CN_TABLE + species * CN_STRIDE);
    }
    return nickname;
}

/* 只有名字串时的反查：命中日文原名→返回中文表条目；否则 0。 */
uint32_t MonName_ReverseLookupJp(const uint8_t *p)
{
    unsigned sp, i;

    if (!p)
        return 0u;
    if (p[0] == 0xFFu || p[0] >= 0xF0u)   /* 空串 / 控制码 / 已是中文 */
        return 0u;

    /* 蛋（タマゴ）特判 */
    if (p[0] == 0x60u && p[1] == 0x6Fu && p[2] == 0x8Bu && p[3] == 0xFFu)
        return EGG_NAME_ADDR;

    for (sp = 1u; sp < NAME_COUNT; ++sp) {
        const uint8_t *cand = (const uint8_t *)(JP_TABLE + sp * JP_STRIDE);
        for (i = 0u; i < JP_STRIDE; ++i) {
            if (cand[i] != p[i])
                break;
            if (cand[i] == 0xFFu)
                return CN_TABLE + sp * CN_STRIDE;
        }
    }
    return 0u;
}

/* ─────────────────────────────────────────────────────────────────────
 * GetMonNickname 入口重写（0x0806B364）
 *   原函数：GetMonData(mon, NICKNAME, dst); StringGetEnd10(dst)
 *          —— StringGetEnd10 会把名字截到 10 字节，中文 3~4 字放不下。
 *   这里完全重实现：取 species + nickname → MonName_ForDisplay → 整名+FF
 *   写进 dst（调用者缓冲，实测 0x020231F0 / gStringVar1，均大缓冲）。
 *   只读，绝不写回 mon/存档。
 * ───────────────────────────────────────────────────────────────────── */
typedef uint32_t (*MonName_GetMonDataFn)(void *mon, int32_t field, void *data);
#define MONNAME_GETMONDATA ((MonName_GetMonDataFn)0x08039F25u)  /* Thumb |1 */

void GetMonNickname_Hook(uint32_t mon, uint8_t *dst)
{
    uint8_t nick[16];
    uint16_t species = 0u;
    const uint8_t *disp;
    unsigned i;

    if (!dst)
        return;
    MONNAME_GETMONDATA((void *)mon, 2, nick);            /* NICKNAME→nick */
    species = (uint16_t)MONNAME_GETMONDATA((void *)mon, 11, &species);
    /* ↑ SPECIES 是 GetMonData 的**返回值 r0**，不写入缓冲。 */
    disp = MonName_ForDisplay(species, nick);
    if (!disp)
        disp = nick;
    for (i = 0u; i < 48u; ++i) {
        dst[i] = disp[i];
        if (disp[i] == 0xFFu)
            break;
    }
}

/* 血条名字 hook A（0x08042440）用：把显示名写进 dst(gDSB+3 大缓冲)，
 * rename-aware（改名的怪保持昵称），返回 EOS(FF) 地址。只读。 */
uint8_t *MonName_HealthboxCopy(uint8_t *dst, uint32_t mon)
{
    uint8_t nick[16];
    uint16_t species = 0u;
    const uint8_t *disp;
    unsigned i;

    if (!dst)
        return dst;
    MONNAME_GETMONDATA((void *)mon, 2, nick);            /* NICKNAME→nick */
    species = (uint16_t)MONNAME_GETMONDATA((void *)mon, 11, &species);
    /* ↑ SPECIES 为 GetMonData 返回值 r0，不写缓冲。 */
    disp = MonName_ForDisplay(species, nick);
    if (!disp)
        disp = nick;
    /* 血条名字区只有 6 个 64B 单元；原版给性别符号留最后一格，
     * 名字最多 5 个字形。这里必须按字形截断：6 个拉丁字（ODDISH）
     * 全写进去会把性别挤到第 7 格，实机就是名字框左侧旧性别 +
     * 上方横线（BUG-39）。F7 汉字按 4B 一个字形计。 */
    i = 0u;
    {
        unsigned glyphs = 0u;

        while (i < 40u && glyphs < 5u) {
            uint8_t c = disp[i];

            if (c == 0xFFu)
                break;
            if (c == 0xF7u && i + 1u < 40u && disp[i + 1u] == 0u) {
                if (i + 3u >= 40u)
                    break;
                dst[i] = disp[i];
                dst[i + 1u] = disp[i + 1u];
                dst[i + 2u] = disp[i + 2u];
                dst[i + 3u] = disp[i + 3u];
                i += 4u;
            } else {
                dst[i] = c;
                i += 1u;
            }
            ++glyphs;
        }
    }
    dst[i] = 0xFFu;
    return dst + i;
}

