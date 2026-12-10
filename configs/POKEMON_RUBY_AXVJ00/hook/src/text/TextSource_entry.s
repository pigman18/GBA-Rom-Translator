@ =============================================================================
@ game.bin: Menu_PrintText @ 0x0806F16C 入口
@
@ 原版前 8 字节：
@   0x0806F16C  B530  push {r4, r5, lr}
@   0x0806F16E  B081  sub  sp, #4
@   0x0806F170  1C05  adds r5, r0, #0   ; r5 = text
@   0x0806F172  1C0B  adds r3, r1, #0   ; r3 = top
@   0x0806F174  061B  lsls r3, r3, #24
@
@ 本桩重放前 4 条，把 text 交给 TextSource_MapText 做纯指针替换，
@ 再回 0x0806F174。r0 在 0x0806F17C 会重新加载，可安全用作跳转暂存。
@ 不写任何内存；未命中时 text 原样返回。
@ =============================================================================

    .cpu arm7tdmi
    .text
    .align 2
    .thumb
    .syntax unified

    .global TextSource_MenuPrintText_Entry
    .thumb_func
    .type TextSource_MenuPrintText_Entry, %function
    .extern TextSource_MapText

TextSource_MenuPrintText_Entry:
    push {r4, r5, lr}
    sub  sp, #4

    @ r0 = text, r1 = top, r2 = left
    push {r1, r2}              @ 保存 top / left（C 调用会破坏 r1/r2）
    adds r0, r0, #0            @ arg0 = text
    bl   TextSource_MapText
    adds r0, r0, #0            @ r0 = 映射后的 text（未命中即原值）
    pop  {r1, r2}              @ 恢复 top / left

    adds r5, r0, #0            @ 原版 0x0806F170：r5 = text
    adds r3, r1, #0            @ 原版 0x0806F172：r3 = top

    ldr  r0, =(0x0806F174 | 1) @ ★ Thumb 位必须置 1；r0 稍后重载
    mov  r12, r0
    bx   r12
    .pool
    .size TextSource_MenuPrintText_Entry, .-TextSource_MenuPrintText_Entry

.end
