; =============================================================================
; [P45] 占位符串分派器重写（StringExpandPlaceholders 的 \01 出口）
;
; 原 0x080046D4（VERIFIED 反汇编）：
;   push {lr}
;   cmp  r0,#0xD ; bhi -> 0x083E941C
;   ldr  r1,=0x081BBAC8 ; r0=table[id] ; bl 0x081B12D4 (= bx r0, 尾调 handler)
;   返回 r0 = 名字串指针（\01 的 handler 返回 0x02024C04，SB2 日文名）
;
; 这里整段换成 C PlaceholderString_Hook：同一语义，
; 只在返回前把日文预设名映射到 pin 区中文（0x09FE0000）。
; 写档路径（SetPresetPlayerName）不经过本函数，所以存档仍是日文。
; =============================================================================

; 调用方式必须 ARMv4T 合法，且不能破坏 r0（r0 = 占位符 id）：
;   - 用 ldr r0 装函数地址会覆盖 id（实测 id 变成 0x0860F0E9）；
;   - bx r3 thunk = 0x081B12DE（ROM 自带，紧挨 0x081B12D4 的 bx r0）。
.org 0x080046D4
    push    {lr}
    ldr     r3, =PlaceholderString_Hook + 1   ; +1 = thumb 位
    bl      0x081B12DE                        ; bl thunk(bx r3)，r0=id 原样传给 C
    pop     {r1}
    bx      r1
    .pool
