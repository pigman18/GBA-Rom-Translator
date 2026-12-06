; =============================================================================
; PartyMenuDoPrintMonNickname（0x0806B288）：队伍界面名字改查中文表（BUG-13）
; -----------------------------------------------------------------------------
; 权威依据 tools/pokeruby/src/party_menu.c:2567
;   void PartyMenuDoPrintMonNickname(u8 monIndex, int b, const u8 *nameBuffer)
;   { CpuFastFill(0, gTileBufferPtr, 0x400);
;     Text_InitWindow8004E3C(&gWindowTemplate_81E6CAC, gTileBufferPtr, nameBuffer);
;     CpuFastCopy(gTileBufferPtr, OBJ_VRAM1 + (monIndex * 0x400), 0x200); }
;
; AXVJ 地址（GDB 实测）：0x0806B288
;   入口 12 次（6 只 x 2 次重绘）：r0=monIndex, r1=0, r2=nameBuffer(0x03007DC8)
;   前 4 条（8 字节，被跳板覆盖）：
;     0x0806B288  B510  push {r4,lr}
;     0x0806B28A  B081  sub sp,#4
;     0x0806B28C  0600  lsls r0,#24
;     0x0806B28E  0609  lsls r1,#24
;   之后从 0x0806B290 的 0E09 继续。
;
; ── 跳板布局（字面量必须落在 0x0806B28C）──────────────────────────────
;   0x0806B288: 4B00  ldr r3,[pc,#0]   PC=(0x0806B288+4)&~3 = 0x0806B28C
;   0x0806B28A: 4718  bx r3
;   0x0806B28C: <hook|1>  4B 字面量（覆盖原 0600/0609，这两条在 hook 里重放）
;
; ── ★ 曾经的致命 bug（2026-11-23，前八次失败的真因）──────────────────
; hook 里 pop {r3} 把调用者返回地址弹出后**丢弃**，接着重放
; push {r4,lr} —— 但此时 lr 已是 bl 之后的假值（指向 hook 内部）。
; 原函数把这个假 lr 入栈，返回时跳回 hook 内部
; ⇒ 只执行 1 次就偏离流程（GDB：应为 12 次，实际 1 次）。
; 修法：pop {r3} 后 mov lr, r3。
; 诊断方法：让查表函数永远返回 0（完全不替换数据），仍只命中 1 次
; ⇒ 证明问题在 hook 机制而非中文数据。**改渲染层先验证空操作版等价性。**
;
; ── 蛋（species 0）────────────────────────────────────────────────────
; 蛋显示「タマゴ」，它**不在物种名表里**（是硬编码串），所以查表查不到。
; 这里在 0x081B5100 写一份「蛋」的中文串，hook 里对 タマゴ 特判返回它。
;
; ── 已证伪的旧路线（别再走）──────────────────────────────────────────
; ① hook 0x0803B11C（日文表 species*6）：GDB 命中 0 次。
; ② PrintNextChar 字符流换源：WIN_STATE 到不了 END → 输入回调停摆。
; ③ Text_InitWindow(0x08002C68) 入口：通用函数每场景 160 次 → 开始菜单卡死。
; ④ 让 GetMonNickname 返回中文指针：调用者忽略返回值（实测）。
; ⑤ 在 0x0806B2E4 改 r2：停摆。
; ⑥ 本函数里调 GetMonData 算 species：队伍界面全黑。
;
; 存档完全不碰 → 串回日版不乱码（与 P10/P12 同一原则）。
; =============================================================================
.org 0x0806B288
    .dh 0x4B00
    .dh 0x4718
.org 0x0806B28C
    .dh (PartyMenuDoPrint_Hook | 1) & 0xFFFF
    .dh ((PartyMenuDoPrint_Hook | 1) >> 16) & 0xFFFF

; 2026-12-05：名字起点按实际长度动态右对齐。
; 原 0x0806B2AE `bl 0x08002CFC` 改跳 PartyName_X_Tramp（ROM 跳板，bl 可达）。
; 跳板再 ldr/bx 到 game.bin 的 PartyName_AdjustX 决定最终 x；
; 短名保持表值，超宽才左移。跳板放 0x081B5150（summary 跳板之后、
; FontType1Map 0x081B51AC 之前的 0x00 空洞）。
.org 0x0806B2AE
    bl PartyName_X_Tramp
.org 0x081B5150
PartyName_X_Tramp:
    push {r0, r1, r2, r3, lr}       ; [0]=r0 [4]=r1 [8]=r2 [12]=x [16]=lr
    add r0, r3, #0                  ; arg0 = x
    ldr r2, [sp, #20]               ; arg2 = y（调用者栈顶，单位=图块行）
    ldr r3, =(PartyName_AdjustX | 1) ; arg1 = text 已在 r1
    bl PartyName_via                ; thunk 用 r3 跳到 game.bin
    str r0, [sp, #12]               ; 新 x 写回保存槽
    ldr r0, [sp, #0]                ; 恢复 window
    ldr r1, [sp, #4]                ; 恢复 text
    ldr r2, [sp, #8]                ; 恢复 r2=1
    ldr r3, [sp, #12]               ; r3 = 新 x
    add sp, #20                     ; 20B 全部弹出，回到原函数栈（[sp]=y）
    bl 0x08002CFC                   ; 原 Text_InitWindow8004E3C（ROM 内，bl 可达）
    ldr r3, =0x0806B2B3             ; 回到 0x0806B2B2 的 adds r0,r4,#0
    bx r3
PartyName_via:
    bx r3
.pool

; -----------------------------------------------------------------------------
; 「蛋」的中文串（供 hook 对 タマゴ 特判时返回）
;   蛋 = charmap 编码 0x02EE → F7 00 02 EE FF
;   放在 0x081B5100（原版连续 0x00 空洞，未被任何 .org 占用）
;
; ⚠ 2026-11-23：曾在 8×8 small 槽里实测「蛋」糊成残字，当时擅自改成「卵」。
;   用户明确禁止改翻译 ⇒ 恢复为「蛋」。字形问题已由 Unifont 8x9 字库解决
;   （scripts/font/unifont_to_small_bdf.py）。
; -----------------------------------------------------------------------------
.org 0x081B5100
EggNameChs:
    .db 0xF7, 0x00, 0x02, 0xEE, 0xFF

; -----------------------------------------------------------------------------
; BUG-36: TM/HM 学习列表状态描述符（2026-12-06）
; DrawMonDescriptorStatus @ 0x08068EB8
;   前 8 字节被跳板覆盖：
;     0x08068EB8 B5F0 push {r4,r5,r6,r7,lr}
;     0x08068EBA 1C04 adds r4,r0,#0
;     0x08068EBC 0624 lsls r4,r4,#24
;     0x08068EBE 0E24 lsrs r4,r4,#24
;   非目标 offset 由 entry.s 重放后回 0x08068EC0。
; -----------------------------------------------------------------------------
.org DrawMonDescriptorStatus
    .dh 0x4B00
    .dh 0x4718
.org DrawMonDescriptorStatus + 4
    .dh (DrawMonDescriptorStatus_Hook | 1) & 0xFFFF
    .dh ((DrawMonDescriptorStatus_Hook | 1) >> 16) & 0xFFFF
