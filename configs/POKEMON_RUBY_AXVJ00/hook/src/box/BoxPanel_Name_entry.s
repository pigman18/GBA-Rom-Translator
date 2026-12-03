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
