@ =============================================================================
@ PocketName_entry.s — 背包口袋名（BG 固定文字）
@
@ 静态：0x0809FEB0  push {r4,r5,r6,r7,lr} / adds r5,r0,#0
@                   lsls r1,r1,#0x1b / lsrs r4,r1,#0x18
@       前 8 字节被跳板覆盖，非目标回 0x0809FEB8 重放 4 条。
@ 滑动：0x0809FEF0  push {r4,r5,r6,r7,lr} / adds r6,r0,#0
@                   lsls r1,r1,#0x18 / lsrs r5,r1,#0x18
@       前 8 字节被跳板覆盖，非目标回 0x0809FEF8 重放 4 条。
@
@ ★ C 返回 1 = 已接管；0 = 重放原函数。
@ ★ ARMv4T 无寄存器 blx：统一 ldr r3,=C / bl thunk(bx r3)。
@ =============================================================================
    .cpu arm7tdmi
    .text
    .align 2
    .thumb
    .syntax unified

    .global PocketName_StaticHook
    .thumb_func
    .type PocketName_StaticHook, %function
PocketName_StaticHook:
    push {r0, r1, lr}
    bl   PocketName_DrawStatic_C
    cmp  r0, #1
    beq  _PN_static_done

    @ 重放原函数前 4 条
    pop  {r0, r1}
    pop  {r3}
    mov  lr, r3
    push {r4, r5, r6, r7, lr}
    adds r5, r0, #0
    lsls r1, r1, #0x1b
    lsrs r4, r1, #0x18
    ldr  r3, =0x0809FEB9
    bx   r3

_PN_static_done:
    pop  {r0, r1}
    pop  {r3}
    mov  lr, r3
    bx   lr

    .global PocketName_SlideHook
    .thumb_func
    .type PocketName_SlideHook, %function
PocketName_SlideHook:
    ldr  r3, [sp, #0]           @ 中继 push 的 dir
    add  sp, #8                 @ 丢弃中继栈帧
    push {r0, r1, r2, r3, lr}
    bl   PocketName_DrawSlide_C
    cmp  r0, #1
    beq  _PN_slide_done

    @ 重放原函数前 4 条
    pop  {r0, r1, r2, r3}
    pop  {r3}
    mov  lr, r3
    push {r4, r5, r6, r7, lr}
    adds r6, r0, #0
    lsls r1, r1, #0x18
    lsrs r5, r1, #0x18
    ldr  r3, =0x0809FEF9
    bx   r3

_PN_slide_done:
    pop  {r0, r1, r2, r3}
    pop  {r3}
    mov  lr, r3
    bx   lr

    .align 2
    .size PocketName_StaticHook, .-PocketName_StaticHook
    .pool
