@ =============================================================================
@ DrawMonDescriptorStatus_entry.s — BUG-36/37
@
@ 入口：DrawMonDescriptorStatus（日版 0x08068EB8）
@   r0 = monIndex, r1 = descriptorOffset
@
@ ROM 跳板覆盖原函数前 8 字节：
@   0x08068EB8  B5F0  push {r4,r5,r6,r7,lr}
@   0x08068EBA  1C04  adds r4,r0,#0
@   0x08068EBC  0624  lsls r4,r4,#24
@   0x08068EBE  0E24  lsrs r4,r4,#24
@   → 0x08068EC0 0609 lsls r1,r1,#24（非目标回跳点）
@
@ 非目标 offset：重放上述前 4 条，跳回 0x08068EC0。
@ 目标 offset：entry 先调 IsDoubleBattle（0x0807593C），把结果作为
@   C 的第三参数；C 画完直接返回调用者。
@
@ ★ 为什么由 entry 调 IsDoubleBattle：
@   ARM7TDMI/ARMv4T 没有寄存器版 blx；C 里的函数指针调用可能生成非法
@   指令。entry 用 ldr r3,=(0x0807593C|1) + bl thunk(bx r3) 是安全形式。
@
@ ★ 与 PartyMenuDoPrint_Hook 同教训：pop 出来的返回地址必须放回 lr，
@   不能写非法 `pop {lr}`。
@ =============================================================================
    .cpu arm7tdmi
    .text
    .align 2
    .thumb
    .syntax unified
    .global DrawMonDescriptorStatus_Hook
    .thumb_func
    .type DrawMonDescriptorStatus_Hook, %function

DrawMonDescriptorStatus_Hook:
    push {r0, r1, r2, r3, lr}       @ 20B；[sp,#16] = 调用者 lr

    @ 只有 0x00 / 0x8C / 0x9A / 0xA8 需要走 C；其它 offset 直接重放原函数
    cmp  r1, #0x00
    beq  _DMD_target
    cmp  r1, #0x8C
    beq  _DMD_target
    cmp  r1, #0x9A
    beq  _DMD_target
    cmp  r1, #0xA8
    beq  _DMD_target
    b    _DMD_replay

_DMD_target:
    ldr  r3, =0x0807593D            @ IsDoubleBattle | 1
    bl   _DMD_bx                    @ r0 = isDouble
    adds r2, r0, #0                 @ C arg3 = isDouble（Thumb-1 无 mov r2,r0）
    ldr  r0, [sp, #0]               @ C arg1 = monIndex
    ldr  r1, [sp, #4]               @ C arg2 = descriptorOffset
    ldr  r3, =DrawMonDescriptorStatus_C   @ Thumb C 符号（与 PartyMenuDoPrint 同模式）
    bl   _DMD_bx                    @ r0 = 1 表示已处理，0 表示走原函数
    cmp  r0, #1
    beq  _DMD_handled

    @ C 拒绝（字库/映射不满足）：回落原函数
_DMD_replay:
    pop  {r0, r1, r2, r3}
    pop  {r3}
    mov  lr, r3

    push {r4, r5, r6, r7, lr}       @ 0x08068EB8 B5F0
    adds r4, r0, #0                 @ 0x08068EBA 1C04
    lsls r4, r4, #24                @ 0x08068EBC 0624
    lsrs r4, r4, #24                @ 0x08068EBE 0E24

    ldr  r3, =0x08068EC1            @ 0x08068EC0 | 1
    bx   r3

_DMD_handled:
    pop  {r0, r1, r2, r3}
    pop  {r3}
    mov  lr, r3
    bx   lr

_DMD_bx:
    bx   r3

    .align 2
    .size DrawMonDescriptorStatus_Hook, .-DrawMonDescriptorStatus_Hook
    .pool
