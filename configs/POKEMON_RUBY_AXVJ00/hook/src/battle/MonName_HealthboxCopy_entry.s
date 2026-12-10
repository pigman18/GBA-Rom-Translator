@ =============================================================================
@ MonName_HealthboxCopy_entry.s — 战斗血条名字：完整中文名 + 0x2B 装饰写入
@
@ ── 权威源码（tools/pokeruby/src/battle_interface.c:1495 sub_80451A0）────────
@ 完整流程（这是唯一权威）：
@
@   u8 nickname[POKEMON_NAME_LENGTH];                       // 10
@   StringCopy(gDisplayedStringBattle, "{HIGHLIGHT RED}");   // 3B 前缀
@   GetMonData(pkmn, MON_DATA_NICKNAME, nickname);
@   StringGetEnd10(nickname);                               // 硬截断 10B
@   ptr = StringCopy(gDisplayedStringBattle + 3, nickname); // ← hook A (0x08042440)
@   ptr[0..] = FC 03 02 / FC 01 0A|0B / FC 13 37
@   ptr = &eBattleInterfaceGfxBuffer[0x520 + pos * 0x180];   // = 0x02000520 + pos*0x180
@   RenderTextHandleBold(ptr, gDisplayedStringBattle);       // 强制 tm=2 buffered
@   // ↓ 原名 0x2B/0x2C/0x2D 覆盖段（hook B 只保留 0x2B 装饰）
@   if (LANGUAGE==1 && !isEgg) { while(*p!=EOS) { ... CpuCopy32(elem, ptr+0x40*i, 32); i++; p++; } }
@   for (; i < 7; i++) CpuCopy32(elem 0x2B, ptr+64*i, 32);
@
@ ── AXVJ 反汇编（全部实测）──────────────────────────────────────────────
@   0x0804243A  adds r4, #3              ; r4 = gDisplayedStringBattle + 3
@   0x0804243C  adds r0, r4              ; r0 = dst
@   0x0804243E  mov  r1, sp              ; r1 = 局部 nickname（10B）
@   0x08042440  bl   0x080042E8          ; StringCopy(dst, nickname)  ← hook A
@   0x08042444  adds r6, r0              ; r6 = EOS 地址 ★ 依赖返回值
@
@   0x080424D8  ldr  r0, =0x02000520     ; eBattleInterfaceGfxBuffer + 0x520
@   0x080424DA  adds r6, r1, r0          ; r6 = 0x02000520 + pos*0x180
@   0x0804252C  mov  r8, r0              ; r8 = StringLength(buf+3) - 6
@   0x0804252E  adds r0, r6              ; r0 = tileData
@   0x08042530  adds r1, r4              ; r1 = gDisplayedStringBattle
@   0x08042532  bl   0x08002CC0          ; RenderTextHandleBold（强制 tm=2）
@   0x08042536  movs r5, #3              ; ★ 覆盖循环起点（hook B）
@   0x0804253A  cmp  r7, r8 / bcs 0x80425A8
@   0x0804253E  ldr  r0, =0x0202362C     ; 名字串
@   0x08042542  ldrb r1, [r0]            ; 每字节选 elem 0x2B/2C/2D
@   0x0804258E  bl   0x08040EF8          ; GetHealthboxElementGfxPtr
@   0x08042598  bl   0x081B1294          ; CpuSet(elem, ptr+64*i, 32B) 只写 up 片
@   0x080425A8  ... 第二段：EWRAM → VRAM
@
@ ── 为什么名字必须由 hook A 写（不能用原版 nickname）──────────────────
@ nickname[10] 是 Gen3 存档定长字段。中文 3 字 = 12B 塞不下：
@   StringGetEnd10 硬截断 → 第 3 字的 hi lo 丢失
@   GDB 实测：f7 00 0b bd | f7 00 0d 8c | f7 00        ← 只剩 2 字节
@ 而 dst = gDisplayedStringBattle + 3 是全局缓冲，空间充足，写 12B 安全。
@ ⇒ hook A 用 species 查中文名表，直接写完整名到 dst。
@ 存档完全不碰 → 串回日版不乱码（与队伍 BUG-13、P12 同一原则）。
@
@ ── 为什么必须接管 hook B（0x2B 装饰）──────────────────────────────────
@ 我们的 buffered 引擎（PrintNextChar_hook.c）已经把中文画进 EWRAM 缓冲：
@ 每个字占 1 个 64B 单元，只写 bytes 24..63（Small 字形 ink 行 6..15）。
@ bytes 0..23（row0..5）是血条框装饰（00/00/66/77/33/22），引擎不写；
@ 原版由这段循环在 Rendering 之后补写，因此不能整段跳过，否则旧名字
@ 残影留在 row0..5，屏上表现为名字重影/加粗。
@
@ 原版循环不能原样执行：
@   · 中文 F7 00 hi lo 被当 4 个独立字节 → 1 汉字吃掉 4 次 i++
@   · 3 汉字 = 12 次 >> 上限 7；r8=len-6 还会越出 0x180 名字区
@   · 逐字节选元素时，hi/lo 落进 0x37..0x4F 等区间会选中 0x2C/0x2D
@
@ 本 hook 只写 elem 0x2B 的前 24B（row0..5）到 0..6 号单元，
@ 保留 bytes 24..31（row6..7）给引擎字形；尾部空白单元随后由
@ hook C/D 的 _Healthbox_BlankCells 用完整 64B 覆盖。
@
@ ── 为什么不用 0x08042430（GetMonData）────────────────────────────────
@ 0x0804242E `mov r2, sp` 的 sp 是 sub_80451A0 的局部 nickname[10]
@ （源码 1497 行），只有 10 字节。长名字往这里写会溢出，压坏紧跟其后的
@ gender/species/language/ptr（源码 1498-1504）。旧版 hook 在这里，方向就错了。
@
@ ── 铁律 ─────────────────────────────────────────────────────────────
@ 所有 `ldr r3, =0x08xxxxxx` 必须 |1（Thumb 位）；bx 到偶数会切 ARM 模式跑飞。
@ =============================================================================

    .cpu arm7tdmi
    .text
    .align 2
    .thumb
    .syntax unified

    .global MonName_HealthboxCopy_Hook
    .thumb_func
    .type MonName_HealthboxCopy_Hook, %function

@ ── hook A：0x08042440  StringCopy(dst=gDSB+3, src=nickname) ─────────────
@ 进入：r0 = dst, r1 = src(局部 nickname), r5 = mon
@ 退出：r0 = EOS 地址（与 StringCopy 契约一致，0x08042444 的 adds r6,r0 依赖它）
MonName_HealthboxCopy_Hook:
    @ 统一 rename-aware：调用 C MonName_HealthboxCopy(dst, mon)（只读）。
    @ r0=dst, r1=nickname(忽略), r5=mon；返回 EOS(FF 地址) 供 0x08042444 adds r6,r0。
    push {lr}
    adds r1, r5, #0
    ldr  r3, =MonName_HealthboxCopy
    movs r2, #1
    orrs r3, r2
    bl   _Nick_bx_r3
    pop  {r1}
    bx   r1

_Nick_bx_r3:
    bx   r3

    .align 2
    .size MonName_HealthboxCopy_Hook, .-MonName_HealthboxCopy_Hook


@ ── hook B：0x08042536  血条名字缓冲 up 片装饰写入 ─────────────────────
@ 进入：r8 = 循环次数（len-6），r6 = EWRAM tile 缓冲基址，r4 = 名字串
@ 任务：给 7 个 64B 单元的 up 片前 24B 写 elem 0x2B 装饰，然后跳到
@       0x080425A9（第二段 EWRAM→VRAM 拷贝）。
@
@ ── 原版 0x08042536..0x080425A6（实测反汇编）──────────────────────────
@   r5 = 3，r7 = 0
@   while (r7 < r8):
@     c = gDisplayedStringBattle[r5]
@     elem = 0x2C (0x37..0x4A / 0x87..0x9A)
@          | 0x2D (0x4B..0x4F / 0x9B..0x9F)
@          | 0x2B (其它)
@     r0 = GetHealthboxElementGfxPtr(elem)   @ 0x08040EF8
@     CpuSet(r0, r6 + (r7 << 6), 0x04000008) @ 拷 32B 到 up 片
@     r7++，r5++
@   即：只写每个单元的 up 片，dn 片（字形）不碰。
@
@ ── 为什么不能原样执行 ─────────────────────────────────────────────────
@   1) r8 = StringLength(gDSB) - 6 是**字节数**；中文 3 字名 = 14，
@      会写 14 个单元（896B），越出本血条的 0x180 名字区。
@   2) 对中文 F7 00 hi lo 逐字节选元素，hi/lo 落在 0x37..0x4F 等区间时
@      会选中 0x2C/0x2D 字形元素，而不是 0x2B 装饰。
@   3) 本引擎（buffered 分支）已经把中文画进每个单元的 bytes 24..63
@      （Small 字形 ink 行 6..15）；若在渲染之后再写满 32B 装饰，
@      会把字形顶部两行（bytes 24..31）盖成 0x22。
@
@ ── 本 hook 做法 ───────────────────────────────────────────────────────
@   固定给 0..6 号单元写 elem 0x2B 的前 24B（row0..5：00/00/66/77/33/22），
@   保留 bytes 24..31（row6..7，引擎字形区）。
@   这与旧渲染器「先写 32B 装饰、再叠 row6..15 字形」的最终字节完全一致；
@   尾部空白单元随后由 hook C/D 的 _Healthbox_BlankCells 用完整 64B 覆盖。
    .global MonName_HealthboxCopy_SkipTiler_Hook
    .thumb_func
    .type MonName_HealthboxCopy_SkipTiler_Hook, %function
MonName_HealthboxCopy_SkipTiler_Hook:
    ldr  r3, =_Healthbox_BlankCell  @ 前 24B 即 elem 0x2B 的 row0..5
    movs r0, #0                     @ cell index 0..6
_HB_Decor_cell:
    lsls r1, r0, #6
    adds r1, r6, r1                 @ dst = r6 + i*64
    ldr  r2, [r3, #0]
    str  r2, [r1, #0]
    ldr  r2, [r3, #4]
    str  r2, [r1, #4]
    ldr  r2, [r3, #8]
    str  r2, [r1, #8]
    ldr  r2, [r3, #12]
    str  r2, [r1, #12]
    ldr  r2, [r3, #16]
    str  r2, [r1, #16]
    ldr  r2, [r3, #20]
    str  r2, [r1, #20]
    adds r0, #1
    cmp  r0, #7
    blt  _HB_Decor_cell
    ldr  r3, =0x080425A9            @ ★ |1，第二段入口
    bx   r3
    .align 2
    .size MonName_HealthboxCopy_SkipTiler_Hook, .-MonName_HealthboxCopy_SkipTiler_Hook



@ ── hook C：0x080425CC  第二段循环次数 r8 = ceil(字数 x 9 / 8) ────────────
@
@ ★ 为什么必须接管 r8（2026-11-24 实测）：
@   原版 r8 = StringLength(gDSB+3) - 6。对日文 6 字节名 = 0（不补空格）。
@   中文名 3 字 = 3 + 12 + 3 + 1 + 1 = 20B  →  r8 = 14
@   14 x 64B = 896B 写进只有 384B（0x180）的名字区
@   ⇒ 越界覆盖 HP 条与框体装饰，实机表现为血条上方整块白斑。
@
@ 正确值：Small 每字 8px（adv=8，2026-11-25 由官方反汇编 cursorX+=8 确认），
@   一个单元 8px 宽，所以 1 字 = 1 单元，r8 = ceil(chars * 8 / 8) = chars。
@   硬上限 6（名字区 0x180 = 6 个 64B 单元），名字区最多容纳 6 个汉字。
@   （步进 9px 的旧算例：1字→2 2字→3 3字→4 4字→5 5字→6 6字→7 单元，已作废。）
@
@ 每轮仍是原版 64B 步进（r5 = 0..r8-1），渲染侧 p0/p1 咬合逻辑
@ 负责让相邻字共享边界单元（PrintNextChar_hook.c 的 grid_emit buffered 分支）。
@
@ ⚠ bl 挂在 0x080425CC（原指令 ），返回地址是 0x080425D0（bge），
@   会跳过 r5 初始化 ⇒ 必须手动重放  +  再跳 bge。
    .global MonName_HealthboxCopy_CopyCells_Hook
    .thumb_func
    .type MonName_HealthboxCopy_CopyCells_Hook, %function
MonName_HealthboxCopy_CopyCells_Hook:
    push {r4, r5, r6, r7, lr}
    sub  sp, #4
    str  r6, [sp]                   @ ★ 保存原始 EWRAM 源基址（性别格搬运用）

    ldr  r4, =0x0202362F            @ gDisplayedStringBattle + 3
    movs r5, #0                     @ 字形计数（汉字 + 性别）
    movs r6, #0                     @ 字节偏移
    movs r7, #0                     @ ★ 10px 累计像素宽（BUG-16）

_Nc_scan:
    ldrb r0, [r4, r6]
    cmp  r0, #255                   @ FF = EOS
    beq  _Nc_calc
    cmp  r5, #6                     @ 最多 6 个「字形格」：5 汉字 + 1 性别符号
    bge  _Nc_calc

    cmp  r0, #0xF7                  @ F7 00 hi lo = 一个汉字（4B）
    bne  _Nc_ctrl
    adds r3, r6, #1
    ldrb r0, [r4, r3]
    cmp  r0, #0
    bne  _Nc_plain
    adds r6, #4
    adds r5, #1                     @ 字形计数（汉字 + 性别，最多 6）
    adds r7, #10                    @ 10px 真实步进；>48px 时性别搬到原 Lv 格
    b    _Nc_scan

_Nc_ctrl:
    cmp  r0, #0xFC                  @ FC xx yy = 扩展控制码（3B）
    bne  _Nc_plain
    adds r6, #3
    b    _Nc_scan

_Nc_plain:
    @ ★ BUG-16：性别符号 0xB5/0xB6 也是**可见字形**（8px），必须计入宽度，
    @ 否则 r8 少算一格，符号右缘被裁（用户实测：蛇纹熊♀ 的 ♀ 右边缺一块）。
    @ 原版这段是逐字节 CpuCopy32（每字节一格），符号自然占格；
    @ 我们按 8px 汉字排版（2026-11-25 起与官方一致），符号按原版 8px 计。
    cmp  r0, #0x20                  @ 小于 0x20 是控制/空格，跳过
    blt  _Nc_skip
    adds r7, #8                     @ 单字节字形计 8px
    adds r5, #1                     @ 性别符号也是字形；r5=6 表示 5 字名 + 性别
_Nc_skip:
    adds r6, #1
    b    _Nc_scan

_Nc_calc:
    @ r7 = 10px 宽度（F7 +10，普通可见字形 +8）。
    @ 主路径只拷前 6 格；5 字名 + 性别时第 7 格（性别）不在这里拷，
    @ 由下面的「性别搬到原 Lv 格」直接写 tile 0x048。
    adds r0, r7, #7
    lsrs r0, r0, #3                 @ r8 = ceil(w / 8)
    cmp  r0, #6                     @ 玩家名字区只有 6 格；第 7 格会绕到左框
    ble  _Nc_set
    movs r0, #6
_Nc_set:
    mov  r8, r0

    @ ★ 2026-11-26 [P40c] 抹掉我方预载「Lv」（tile 72）
    @ ------------------------------------------------------------------
    @   我方结构（GDB CpuSetObj + OAM 实测）：
    @     obj5 名字精灵 tile 0..63（x=126）—— 名字写这里
    @     obj6 等级精灵 tile 64..127（x=190）—— Lv 在 64+8 = 72
    @   ⇒ 名字精灵覆盖不到 tile72，只能在这里直接刷那块 VRAM。
    @   tile72 的绝对地址 = 0x06010000 + 72*32 = 0x06010900。
    @   写 32B 底色 0x22（血条底色），Lv 图案即被抹成空白。
    @   注意：只刷这一格，不碰 obj6 的其它格（冒号/数字仍在）。
    push {r4, r5}
    ldr  r4, =0x06010900            @ tile 72 = 我方预载 Lv
    movs r1, #0x22
    lsls r2, r1, #8
    orrs r1, r2
    lsls r2, r1, #16
    orrs r1, r2                     @ r1 = 0x22222222
    movs r2, #0
_Nc_blank72:
    str  r1, [r4, r2]
    adds r2, #4
    cmp  r2, #32
    blt  _Nc_blank72
    pop  {r4, r5}

    @ ★ BUG-39 V2：5 字名 + 性别（r5=6 且 10px 宽度 > 48）时，
    @ 渲染端已把性别圆整到 cell6 起点（x=48）。主路径只拷 6 格，
    @ 这里把 cell6 的 dn 片（性别 8x8 墨迹）直接写到原 Lv 格 tile 0x048。
    @   tile 0x048 = 0x06010000 + 0x48*32 = 0x06010900（屏幕 x190..197）
    @   cell6 dn 源 = 原始 r6 基址 + 6*64 + 32 = r10 + 0x1A0
    cmp  r5, #6
    bne  _Nc_no_gender_move
    movs r0, #48
    cmp  r7, r0
    ble  _Nc_no_gender_move
    ldr  r0, [sp]                   @ 原始 EWRAM 源基址
    ldr  r1, =0x1A0
    adds r0, r0, r1                 @ 性别 cell6 的 dn 片
    ldr  r1, =0x06010900            @ tile 0x048 = 原 Lv 格
    movs r2, #0
_Nc_move_gender:
    ldr  r3, [r0, r2]
    str  r3, [r1, r2]
    adds r2, #4
    cmp  r2, #32
    blt  _Nc_move_gender
_Nc_no_gender_move:

    @ ★ BUG-40：换人后名字变短时，副本只拷 r8 格，旧名字尾部会留在 VRAM。
    @ 例如 3 字名 r8=5，第 6 格还留着上一只 5 字名的末字「掌」。
    @ 这里把 r8..5 的 EWRAM 源格填成空白名字格，再把 r8 抬到 6，
    @ 让原版循环把空白格一起拷进 VRAM。
    mov  r2, r8
    cmp  r2, #6
    bge  _Nc_no_blank
    ldr  r0, [sp]                   @ EWRAM 源基址
    mov  r1, r8
    lsls r1, r1, #6                 @ r8 * 64
    adds r0, r0, r1                 @ 第一个要清的格
    movs r1, #6
    subs r1, r1, r2                 @ count = 6 - r8
    movs r3, #6
    mov  r8, r3
    bl   _Healthbox_BlankCells
_Nc_no_blank:

    add  sp, #4
    pop  {r4, r5, r6, r7}
    pop  {r0}

    @ 重放被 bl 覆盖的两条原指令，再跳到 bge
    movs r5, #0
    cmp  r5, r8
    ldr  r3, =0x080425D1            @ ★ |1
    bx   r3
    .align 2
    .size MonName_HealthboxCopy_CopyCells_Hook, .-MonName_HealthboxCopy_CopyCells_Hook


@ ── hook D：0x0804264A  敌方路径（备用）的 r8 定型 ────────────────────────
@
@ ★ 2026-11-24 BUG-12 真根因（静态 + RAM 实测双向确认）：
@   sub_80451A0 有**两条**「EWRAM → VRAM」拷贝路径：
@     主路径  0x080425CC（我方）：up = tileNum + i + 2，dn = tileNum + i + 10
@     备用路径 0x0804264A（敌方）：up = tileNum + i + 1，dn = tileNum + i + 9
@   走哪条由 0x080425B8 的守卫决定：
@     0x080425B8  bl GetBattlerSide → cmp r0,#0 → bne 0x0804262C（→ 备用路径）
@   ⇒ 敌方 side=1，**永远走备用路径**。而 hook C 只补在主路径 0x080425CC，
@     备用路径的 r8 一直是原版值 = StringLength(gDSB) - 6。
@
@   实测（产物 ba623905，帧 011，写死敌方 species=288）：
@     gDSB = fc0202 | 3x(f7 00 hi lo) | fc010b b5 | ff  ⇒ StringLength=20
@     r8 = 20 - 6 = 14
@     ⇒ 14 轮 × 64B = 896B 写进只有 0x180(384B) 的名字区：
@        第 14 字节起就在读名字区之外（0x02000820 之后），
@        VRAM tile144 实测等于 RAM 0x02000880（越界 96B）——
@        那里的值 6/7/8 正是血条框的绿色渐变 ⇒ 用户看到的「绿色涂块」。
@     且备用路径 up/dn 两个区间只差 8 格：
@        up = 129..142、dn = 137..150 ⇒ **137..142 重叠**，
@        后半程 up 把前半程已写好的 dn 覆盖掉
@        ⇒ 实测 VRAM 129..141 全是 cell0..12.up（13/13 命中），
@           cell0..4.dn 一个都没留下 ⇒ 汉字下半截全部丢失（破碎残字）。
@
@   对照 origin：ジグザグマ 6 字节 → StringLength=14 → r8=8
@     up = 129..136、dn = 137..144，**不重叠**，正好覆盖 16 格。
@
@   修法：备用路径也接管 r8，用与主路径相同的「字数 → 单元数」公式。
@   进入时 r5 尚未初始化（0x0804264A 后紧跟 movs r5,#0），
@   所以直接复用共享体，再重放 movs r5,#0 / cmp r5,r8 后跳 0x0804264F。
@   0x0804264A: 00 25 45 45 = movs r5,#0 ; cmp r5,r8
@   ⇒ 覆盖 4 字节，返回后重放这两条，落点是 0x0804264E(bge)。
    .global MonName_HealthboxCopy_CopyCellsAlt_Hook
    .thumb_func
    .type MonName_HealthboxCopy_CopyCellsAlt_Hook, %function
MonName_HealthboxCopy_CopyCellsAlt_Hook:
    push {r4, r5, r6, r7, lr}
    sub  sp, #4
    str  r6, [sp]                   @ ★ 保存原始 EWRAM 源基址（BUG-40 清尾用）

    ldr  r4, =0x0202362F            @ gDisplayedStringBattle + 3
    movs r5, #0                     @ 汉字计数
    movs r6, #0                     @ 字节偏移
    movs r7, #0                     @ ★ 累计像素宽（BUG-16）

_Na_scan:
    ldrb r0, [r4, r6]
    cmp  r0, #255                   @ FF = EOS
    beq  _Na_calc
    cmp  r5, #6                     @ 最多 6 个「字形格」：5 汉字 + 1 性别符号
    bge  _Na_calc

    cmp  r0, #0xF7                  @ F7 00 hi lo = 一个汉字（4B）
    bne  _Na_ctrl
    adds r3, r6, #1
    ldrb r0, [r4, r3]
    cmp  r0, #0
    bne  _Na_plain
    adds r6, #4
    adds r5, #1                     @ 字形计数（汉字 + 性别，最多 6）
    adds r7, #10                    @ 10px 真实步进；5 字名 + 性别时第 7 格为性别
    b    _Na_scan

_Na_ctrl:
    cmp  r0, #0xFC                  @ FC xx yy = 扩展控制码（3B）
    bne  _Na_plain
    adds r6, #3
    b    _Na_scan

_Na_plain:
    @ ★ BUG-16：性别符号 0xB5/0xB6 是可见字形（8px），必须计宽。
    cmp  r0, #0x20
    blt  _Na_skip
    adds r7, #8
    adds r5, #1                     @ 性别符号也是字形；r5=6 表示 5 字名 + 性别
_Na_skip:
    adds r6, #1
    b    _Na_scan

_Na_calc:
    @ r7 = 10px 宽度；敌方名字区有 7 格（56px），保留 7 的硬上限。
    @ 5 字名 + 性别时渲染端把性别圆整到 cell6，正好落进第 7 格。
    adds r0, r7, #7
    lsrs r0, r0, #3                 @ r8 = ceil(w / 8)
    cmp  r0, #7                     @ 敌方名字区 7 格
    ble  _Na_set
    movs r0, #7
_Na_set:
    mov  r8, r0

    @ ★ 2026-11-26 [P40c] 抹掉敌方底图自带的「Lv」，只动 dn 片
    @ ------------------------------------------------------------------
    @   用户方案：冒号位换成 Lv（patches/lv_healthbox.asm 的 P40）已经成功，
    @   剩下的问题是「原本的 Lv」还在，那一格要变成空白。
    @
    @   实测（battle_scent 20261126T175255 / 175328）：
    @     · tile143（原 Lv 落址）从未被 CpuSet 写过 —— 它是血条精灵
    @       预载图形，随 OAM 直接引用，ROM 里也搜不到该图案（压缩图）
    @       ⇒ 改元素/改数据都改不到，只能让名字覆盖它。
    @     · 名字缓冲 cell6 @0x02000820：
    @         up 片（前 32B）= tile135 = 框体装饰，row0/1 必须是 00（透明）
    @         dn 片（后 32B）= tile143 = 原 Lv
    @     上一版我连 up 片也写了 0x22，盖掉 row0/1 的透明 ⇒ 框线上边框
    @     被顶出缺口（用户实测：蘑菇状凸起 + 横向断层）。
    @   ⇒ 正确做法：**只填 dn 片，up 片一个字节都不碰**。
    @      ★ 不能抬 r8！抬到 7 会让循环去写 cell6 的 up 片，
    @        而 up 片里是名字缓冲的残留，写上去就把框线顶出缺口
    @        （用户实测两版都是这个现象）。
    @        只填 dn 片缓冲即可 —— 循环写不写 cell6 都无所谓，
    @        因为 dn 片已经在缓冲里被我们改成底色了。
    @   直接刷 VRAM（与己方 tile72 的处理对称，最可靠）：
    @     tile143 绝对地址 = 0x06010000 + 143*32 = 0x060111E0
    push {r4, r5}
    ldr  r4, =0x060111E0            @ tile 143 = 敌方预载 Lv
    movs r1, #0x22
    lsls r2, r1, #8
    orrs r1, r2
    lsls r2, r1, #16
    orrs r1, r2                     @ r1 = 0x22222222（血条底色）
    movs r2, #0
_Na_dn7:
    str  r1, [r4, r2]
    adds r2, #4
    cmp  r2, #32
    blt  _Na_dn7
    pop  {r4, r5}

    @ ★ BUG-40：敌方名字变短时，r8 只拷 r8 格，旧名字尾部会留在 VRAM。
    @ 把 r8..6 的 EWRAM 源格填成空白名字格，再把 r8 抬到 7。
    mov  r2, r8
    cmp  r2, #7
    bge  _Na_no_blank
    ldr  r0, [sp]                   @ EWRAM 源基址
    mov  r1, r8
    lsls r1, r1, #6                 @ r8 * 64
    adds r0, r0, r1
    movs r1, #7
    subs r1, r1, r2                 @ count = 7 - r8
    movs r3, #7
    mov  r8, r3
    bl   _Healthbox_BlankCells
_Na_no_blank:

    add  sp, #4
    pop  {r4, r5, r6, r7}
    pop  {r0}

    @ 重放被覆盖的两条原指令（movs r5,#0 / cmp r5,r8），再跳 bge
    movs r5, #0
    cmp  r5, r8
    ldr  r3, =0x0804264F            @ ★ |1（0x0804264E 是 bge.n，|1 才是 Thumb）
    bx   r3

    .align 2
    .size MonName_HealthboxCopy_CopyCellsAlt_Hook, .-MonName_HealthboxCopy_CopyCellsAlt_Hook


@ ── 共用：把 r1 个空白名字格写到 r0（BUG-40）─────────────────────────────
@ 每格 64B：up 片 = 0x2B 装饰（00/00/66/77/33/22/22/22），dn 片 = 0x22。
@ 换人后新名字比旧名字短时，用它把 EWRAM 源缓冲的尾部格填成空白，
@ 再让原版拷贝循环把空白格一起写进 VRAM，清掉旧名字残留。
@ 入参：r0 = 目标格地址，r1 = 格数；返回后 r0/r1 被改写，r5..r8 不动。
_Healthbox_BlankCells:
    push {r2, r3, r4, lr}
    ldr  r4, =_Healthbox_BlankCell
_BlankCell_loop:
    movs r2, #0
_BlankWord_loop:
    ldr  r3, [r4, r2]
    str  r3, [r0, r2]
    adds r2, #4
    cmp  r2, #64
    blt  _BlankWord_loop
    adds r0, #64
    subs r1, #1
    bne  _BlankCell_loop
    pop  {r2, r3, r4, pc}           @ 连同 push 的 lr 一起弹出，保持栈平衡

    .align 2
_Healthbox_BlankCell:
    .word 0x00000000, 0x00000000, 0x66666666, 0x77777777
    .word 0x33333333, 0x22222222, 0x22222222, 0x22222222
    .word 0x22222222, 0x22222222, 0x22222222, 0x22222222
    .word 0x22222222, 0x22222222, 0x22222222, 0x22222222
