/* TrainerName.c — 玩家/预设名「统一显示」层（只读，绝不写回存档）
 *
 * 背景（2026-12-03 定案）：
 *   预设名表 0x083E9638..（stride 8 的指针表 0x081BC1CC/0x081BC1F4）与
 *   原区串一律保持日文；译文由翻译链路写进固定区 0x09FE0000（pin）。
 *   显示时由本文件把「日文名」换成「pin 区中文串」；写档路径不经过本文件，
 *   所以 SaveBlock2 永远保存日文（用户 2026-12-03 实测：75 53 57 ff）。
 *
 * 两个入口：
 *   TrainerName_ForDisplayAddr(p) — p 是表项绝对地址（列表屏直接打印原区串）
 *   TrainerName_ForDisplayText(p) — p 是日文名内容（\01 展开 / 存档摘要等）
 *   命中返回 pin 区中文串指针，未命中返回 0。
 */
#include <stdint.h>

#define PIN_BASE   0x09FE0000u
#define PIN_STRIDE 16u

/* 原区预设名地址 → pin 索引（只登记已 pin 的两条，其余表项仍走 relocate） */
static const struct {
    uint32_t addr;
    uint8_t  idx;
} s_by_addr[] = {
    { 0x083E9640u, 0u },   /* リクヤ → 祐树 */
    { 0x083E9658u, 1u },   /* ムツミ → 小遥 */
};

/* 日文名内容（含 FF）→ pin 索引（用户默认名与预设表原文互为别名） */
static const struct {
    const uint8_t *jp;
    uint8_t        idx;
} s_by_text[] = {
    { (const uint8_t *)"\x78\x58\x74\xFF", 0u },   /* リクヤ */
    { (const uint8_t *)"\x75\x53\x57\xFF", 0u },   /* ユウキ */
    { (const uint8_t *)"\x71\x62\x70\xFF", 1u },   /* ムツミ */
    { (const uint8_t *)"\x6a\x79\x56\xFF", 1u },   /* ハルカ */
};

static int TrainerName_EqUntilFF(const uint8_t *a, const uint8_t *b)
{
    unsigned i;
    if (!a || !b)
        return 0;
    for (i = 0u; i < 8u; ++i) {
        if (a[i] != b[i])
            return 0;
        if (a[i] == 0xFFu)
            return 1;
    }
    return 0;
}

/* 表项地址直接命中（列表屏：text 指针就是原区串地址） */
const uint8_t *TrainerName_ForDisplayAddr(const uint8_t *p)
{
    unsigned i;
    uint32_t a = (uint32_t)(uintptr_t)p;
    for (i = 0u; i < sizeof(s_by_addr) / sizeof(s_by_addr[0]); ++i) {
        if (a == s_by_addr[i].addr)
            return (const uint8_t *)(uintptr_t)(PIN_BASE + s_by_addr[i].idx * PIN_STRIDE);
    }
    return 0;
}

/* 内容命中（\01 展开 / 摘要 / 菜单：拿到的是日文名字节流） */
const uint8_t *TrainerName_ForDisplayText(const uint8_t *p)
{
    unsigned i;
    if (!p || p[0] == 0xFFu || p[0] >= 0xF0u)   /* 空串 / 控制码 / 已是中文 */
        return 0;
    for (i = 0u; i < sizeof(s_by_text) / sizeof(s_by_text[0]); ++i) {
        if (TrainerName_EqUntilFF(p, s_by_text[i].jp))
            return (const uint8_t *)(uintptr_t)(PIN_BASE + s_by_text[i].idx * PIN_STRIDE);
    }
    return 0;
}

/* ─────────────────────────────────────────────────────────────────────
 * 串内替换（原地）：名字不在串首时（「是リクヤ君吧？」/「与ユウキ的战斗」），
 * 把 **RAM 中** 的串原地改写：日文名 → pin 区中文串，尾部字节搬移。
 * 只在 EWRAM/IWRAM 生效（ROM 里的表项走 TrainerName_ForDisplayAddr）；
 * 只改显示副本，绝不写回 ROM / SaveBlock2。
 * 链接脚本只有 ROM 段、无 .bss，所以这里不使用任何 static 缓冲。
 * ───────────────────────────────────────────────────────────────────── */
#define RW_RAM_LO 0x02000000u
#define RW_RAM_HI 0x03008000u
#define RW_MAX 200u

static unsigned TrainerName_LenUntilFF(const uint8_t *p, unsigned cap)
{
    unsigned n = 0u;
    while (n < cap && p[n] != 0xFFu)
        ++n;
    return n;
}

int TrainerName_RewriteInPlace(uint8_t *text)
{
    unsigned i = 0u, len, hit = 0u;
    uintptr_t a = (uintptr_t)text;

    if (a < RW_RAM_LO || a >= RW_RAM_HI)
        return 0;
    /* 串首可能已经是中文（「是\01君吧？」展开后 = F7…），不能按 >=0xF0 整串拒。 */
    if (!text[0])
        return 0;

    len = TrainerName_LenUntilFF(text, RW_MAX);
    while (i < len) {
        const uint8_t *rep = TrainerName_ForDisplayText(text + i);
        if (rep) {
            unsigned rl = TrainerName_LenUntilFF(rep, 32u);
            unsigned jl = TrainerName_LenUntilFF(text + i, 32u);
            unsigned tail = len - (i + jl) + 1u;   /* 含 FF */
            unsigned k;
            if (len + (rl - jl) >= RW_MAX)
                break;
            /* 尾部右移（从后往前，等价 memmove） */
            for (k = 0u; k < tail; ++k) {
                text[len + (rl - jl) - k] = text[len - k];
            }
            for (k = 0u; k < rl; ++k)
                text[i + k] = rep[k];
            i += rl;
            len += rl - jl;
            hit = 1u;
            continue;
        }
        ++i;
    }
    return hit ? 1 : 0;
}

/* ─────────────────────────────────────────────────────────────────────
 * StringExpandPlaceholders 的占位符分派器（原 0x080046D4）整体重写。
 *
 * 原逻辑：id ≤ 0xD → 查表 0x081BBAC8 取 handler 地址 → 尾调 → 返回名字指针；
 *         id > 0xD → 返回 0x083E941C。
 * 这里保持同一语义，只在返回前把「日文名」映射成 pin 区中文串。
 * \01（玩家名）的 handler 返回 0x02024C04（SB2 日文名），所以确认框/摘要/菜单
 * 全部自动变中文，而写档路径（SetPresetPlayerName）不经过本函数。
 * ───────────────────────────────────────────────────────────────────── */
#define PH_TABLE 0x081BBAC8u

uint32_t PlaceholderString_Hook(uint32_t id)
{
    typedef uint32_t (*Fn)(void);
    uint32_t p;

    if (id <= 0xDu) {
        uint32_t addr = *(volatile const uint32_t *)(PH_TABLE + id * 4u);
        p = ((Fn)(addr | 1u))();
    } else {
        /* 原版：id > 0xD 直接返回数据串 0x083E941C，不调 handler。
         * 曾经在 else 分支也调 handler，PC 跳进 ROM 数据 → mGBA
         * "Jumped to invalid address"，bot 侧由 stall 看门狗抓出。 */
        p = 0x083E941Cu;
    }

    {
        const uint8_t *cn = TrainerName_ForDisplayText((const uint8_t *)(uintptr_t)p);
        if (cn)
            return (uint32_t)(uintptr_t)cn;
    }
    return p;
}
