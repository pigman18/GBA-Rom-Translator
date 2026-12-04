@ =============================================================================
@ src/box/BoxPanel_Name_entry.s — 盒子信息面板刷新函数的跳板
@ -----------------------------------------------------------------------------
@ 0x08094AB0（刷新盒子信息面板）前 8B 换成 ldr+bx 桩，本文件：
@   1) 调 BoxPanel_Name_C()：只把行0 昵称改成中文（12px 原样打印）；
@   2) 回放被覆盖的 4 条原指令（push {lr} / ldr r1,=0x02000000 /
@      movs r2,#0xC2 / lsls r2,r2,#4）；
@   3) 跳回 0x08094AB8 续跑（之后是三行打印）。
@ 不碰 PrintNextChar、不切字号、不改颜色、不重排。
@ =============================================================================
    .cpu arm7tdmi
    .syntax unified
    .thumb
    .text
    .align 2

    .global BoxPanel_Name_Entry
    .thumb_func
    .type BoxPanel_Name_Entry, %function
    .extern BoxPanel_Name_C

BoxPanel_Name_Entry:
    push {lr}
    bl BoxPanel_Name_C
    pop {r3}
    mov lr, r3

    /* stolen 0x08094AB0..0x08094AB7 */
    push {lr}
    ldr r1, =0x02000000
    movs r2, #0xC2
    lsls r2, r2, #4

    ldr r3, =(0x08094AB8 | 1)
    bx r3
    .pool

    .size BoxPanel_Name_Entry, .-BoxPanel_Name_Entry

@ =============================================================================
@ 第 10 节配套桩：四行布局（插入「性别+等级」行、道具沉底）
@ -----------------------------------------------------------------------------
@ A) BoxPanel_Row4_Buf —— 替掉 0x08094D62..0x08094D6F（原缓冲+y 算法 14B）
@    in : r0 = r4*36（循环已算好），r4 = 行号
@    out: r0 = 该行文本缓冲，r2 = 该行 tile 行号 y，r5 = 0x02000C35
@    ⚠ MenuPrint(0x0806F16C) 第 3 参不是调色板，是 tile 行号：0x08002C68 直接写进
@      TextPrinter +0x1C(curY)，打印器再按 (curY+curTY)>>1 定行。传错会同 y 互相覆盖。
@    r4=0/1 原式（0xC35 + r4*36，y = 0x0B + 2*r4 → 11/13）
@    r4=2 → 0x0203E000（自用 scratch，y=15）：先调 BoxPanel_Row4_Build 现组「性别+Lv」
@            （行1 已由 0x08094C90 建好，尾巴 05 pp 符号 就在那儿，性别从这里捡）
@    r4=3 → 0x02000C7D（原道具行，y=17 → 道具沉到第 4 行）
@    ⚠ 补丁点是 ldr+bx（没压返回地址），所以本桩**不能 bx lr**，
@      必须显式跳回 0x08094D70；否则会跳回外层函数的返回点、把绘制函数栈打乱。
@ =============================================================================
    .global BoxPanel_Row4_Buf
    .thumb_func
    .type BoxPanel_Row4_Buf, %function
    .extern BoxPanel_Row4_Build
BoxPanel_Row4_Buf:
    ldr r5, =0x02000C35
    cmp r4, #2
    bne 1f
    push {r4, r5}              @ 不用存 lr：返回点写死在下面
    bl   BoxPanel_Row4_Build
    pop  {r4, r5}
    ldr r0, =0x0203E000
    movs r2, #0x0F
    b   9f
1:  cmp r4, #3
    bne 2f
    ldr r0, =0x02000C7D
    movs r2, #0x11             @ 行3 y=17（MenuPrint 第3参是 tile 行号，不是调色板）
    b   9f
2:  lsls r2, r4, #1
    adds r2, #0x0B
    adds r0, r0, r5
9:  ldr r3, =(0x08094D70 + 1)
    bx   r3
    .pool

