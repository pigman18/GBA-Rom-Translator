; =============================================================================
; src/bag/hooks_origin.s — 背包列表
; P37 已撤。P38：left=原版 0x10（0x13/0x11 空隙过大）。
; P39：可见行 cmp #7 防 write_plan 误扩（曾 #0x1F → 框外多画 No.）。
; =============================================================================

; TM 抽屉 Print left @0x080A0A52
.org 0x080A0A52
    mov r2, 0x10

; TM 抽屉可见行上限 @0x080A0AF2（cmp r0,#7 / bhi）
.org 0x080A0AF2
    cmp r0, #7

; 浆果等第二调用 @0x080A0BA8
.org 0x080A0BA8
    mov r2, 0x10

; =============================================================================
; 口袋名（BG 固定文字，不是 sprite）— 2026-12-07
; 静态 0x0809FEB0 / 滑动 0x0809FEF0：前 8 字节改为跳板，回跳 +8。
; C 侧：src/bag/PocketName_hook.c；文本/字号：patches/bag_pocket_names.asm。
; =============================================================================
.org 0x0809FEB0
    .dh 0x4B00
    .dh 0x4718
.org 0x0809FEB4
    .dh (PocketName_StaticHook | 1) & 0xFFFF
    .dh ((PocketName_StaticHook | 1) >> 16) & 0xFFFF

; 滑动函数有 4 个参数（r0..r3）；入口跳板用 r3 跳转会覆盖 dir，
; 所以不改 0x0809FEF0 入口，改唯一调用点 0x0809FDC0 直接 bl entry。
; entry 返回 0 时重放原函数前 4 条并跳 0x0809FEF8。
.org 0x0809FDC0
    ; bl 0x08215284（中继）；手写机器码，避免 armips 标签解析问题
    .dh 0xF175, 0xFA60

; 低地址中继：0x0809FDC0 距 game.bin(0x08800000) 超过 Thumb BL ±4MB。
; 中继只做 ldr r3,=hook / bx r3，不碰 r0..r3（dir 完整）。
.org 0x08215284
    ; push {r3,lr}; ldr r3,[pc,#8]; bx r3; nop x3; .word hook|1
    ; 用机器码写：armips 的 Thumb push/ldr 伪指令在此处报参数错误。
    .dh 0xB508                 ; push {r3, lr} - 保存 dir
    .dh 0x4B02                 ; ldr r3, [pc, #8] -> 0x08215290
    .dh 0x4718                 ; bx r3
    .dh 0x46C0, 0x46C0, 0x46C0
    .word (PocketName_SlideHook | 1)

; 口袋总绘 0x080A0BF4 返回后重画名字（切换动画结束的稳定态）。
; 改 0x0809FDEA 的 bl（原指向 0x080A0BF4）→ 本中继：
;   push {lr}; bl 0x080A0BF4; mov lr,pc; bx r3(C); pop {pc}; .word C|1
.org 0x0809FDEA
    bl 0x082152A0              ; 让 armips 计算 Thumb BL 偏移
.org 0x082152A0
    .dh 0xB500                 ; push {lr}
    bl 0x080A0BF4              ; 原口袋总绘
    ; C 在 0x08803554，距此 ~6.2MB，超 Thumb BL ±4MB：
    ; 用 ldr r3,=C / ldr r0,=ret / mov lr,r0 / bx r3（lr 带 bit0=1 保持 Thumb）
    .dh 0x4B02                 ; ldr r3, [pc, #8]  -> 0x082152B0
    .dh 0x4802                 ; ldr r0, [pc, #8]  -> 0x082152B4
    mov lr, r0                 ; lr = ret|1（Thumb 返回地址）
    .dh 0x4718                 ; bx r3
    .dh 0xBD00                 ; pop {pc}
    .word (PocketName_AfterRedraw_C | 1)
    .word 0x082152AF           ; ret = 0x082152AE | 1

; =============================================================================

; =============================================================================
