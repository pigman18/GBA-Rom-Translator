; =============================================================================
; src/summary/hooks_origin.s — 能力页复杂钩子 ROM 订址桩（armips 专用）
; 逻辑侧: PrintTrainerMemo_* / NameLayoutTiles_*
; IDs: P27 / P29（旧 P28 MetDesc 重拼已并入 P27）
; =============================================================================

; --- [P27] 训练家备忘整段：性格名 + Lv时在…遇到（GetStringWidth 排「性格」）---
; AXVJ @ 0x0809D03C（r0=mon, r1=left, r2=top）
.org SummaryScreen_PrintTrainerMemo
    ldr r3, =(SummaryScreen_PrintTrainerMemo_Hook | 1)
    bx r3
.pool

; --- [P29] 能力页物种名旁 ♂/♀：从 bl StringLength 起按像素宽算格 ---
; 原 @ 0x0809D256；D230..D254 与 D274 物种名表字面量留给 patch-table
; 进入时 r0=name（D254 adds r0,r4）、r5=mon
.org SummaryScreen_NameLayoutTiles
    mov r1, r5
    ldr r3, =(SummaryScreen_NameLayoutTiles_Hook | 1)
    bl SummaryScreen_NameLayoutTiles_via
    b SummaryScreen_NameLayoutTiles_Epilogue
SummaryScreen_NameLayoutTiles_via:
    bx r3
.pool

; --- [S04] 摘要左栏昵称行改中文（BUG-30 后续，2026-12-05）---
; 信息页左栏绘制函数 0x0809C39C：
;   0x0809C3D6  蛋分支   bl GetMonNickname(0x0806B364)
;   0x0809C4A8  非蛋分支 bl GetMonNickname
; 两处的 dst 都是常量 0x020231F0（gStringVar1 0x020231CC + 0x24，
; 到 0x020232CC 还有 0xDC 字节），足够容纳 GetMonNickname_Hook 的 ≤48B。
; ★ 入口级改写（0x0806B364）已因队伍菜单 12B 小栈缓冲停用；
;   这里只挂这两个**已知大缓冲**调用点，其余 30+ 个调用者保持原版。
; 蛋行的タマゴ经 MonName_ForDisplay 原样返回（species 无效/名字不等）。
.org 0x0809C3D6
    bl NickSummary_Tramp
.org 0x0809C4A8
    bl NickSummary_Tramp

; 昵称行整体左移 1 格（BUG-30 后续，显示优先）：
;   原版按 8px/字给日文留位（名字从 x32/x40 起）。中文 5 字 12px=60px
;   会压到右框；这里把名字起点左移一格，和下方种族名一样靠左排：
;     等级<10  : 0x0809C4C0 movs r2,#4 -> #3（x32 -> x24）
;     等级>=10 : 0x0809C4D4 movs r2,#5 -> #4（x40 -> x32）
;   ★ 只调位置，不缩字号（用户口径：显示优先，不做美观性改动）。
.org 0x0809C4C0
    .dh 0x2203
.org 0x0809C4D4
    .dh 0x2204

; 跳板放在 0x081B50D8（原版空洞，battle 跳板 0x081B5098..0x081B50D3 之后，
; party 蛋串 0x081B5100 之前，共 40B 可用）。
.org 0x081B50D8
NickSummary_Tramp:
    ldr r3, =(GetMonNickname_Hook | 1)
    bx r3
.pool

; ★ 跳板必须用 r12，不能用 r3：本调用点 r3=top 是第 4 个参数。
