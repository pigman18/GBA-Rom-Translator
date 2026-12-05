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
; 蛋行的タマゴ由 MonName_ForDisplay 特判换成 0x081B5100 的「蛋」串
; （species=0 查不到原名表；只返回指针，不写回存档）。
.org 0x0809C3D6
    bl NickSummary_Tramp
.org 0x0809C4A8
    bl NickSummary_Tramp

; 昵称行改为独立一行、居左（2026-12-05 仿美版三行布局）：
;   Lv 已移到下方「球+Lv+性别」底线（见 patches/summary_name_pos.asm [S05]），
;   昵称行不再带 Lv，两个等级分支都从 x8（left=1）起排：
;     等级<10  : 0x0809C4C0 movs r2,#4 -> #1（x32 -> x8）
;     等级>=10 : 0x0809C4D4 movs r2,#5 -> #1（x40 -> x8）
;   ★ 只调位置，不缩字号（用户口径：显示优先，不做美观性改动）。
.org 0x0809C4C0
    .dh 0x2201
.org 0x0809C4D4
    .dh 0x2201

; --- [S06] 紫色面板向下延长 2 格（仿美版三行左栏，2026-12-05）---
; 左栏面板/文字绘制 0x0809C39C 被状态机调用（0x0809A64E / 0x0809BEFC）。
; ★ 钩子必须挂在 0x0809C3A0（函数体内），不能挂函数入口 0x0809C39C：
;   入口处 bl 会用返回地址覆盖 lr，而本函数自己 push {r4,r5,r6,lr} 之前的
;   lr 正是"调用者的返回地址"。若在 0x0809C39C 用 bl 进跳板，跳板保存/恢复
;   到的是 0x0809C3A4（被覆盖后），函数尾部 bx 就跳回自身、r0 也已是垃圾
;   ⇒ 一打开摘要就重启（2026-12-05 实测）。
; 改挂 0x0809C3A0：此时 prologue 已把真正的返回地址压栈，lr 可安全用。
; 跳板保存 r0（mon）+ lr(=0x0809C3A4)，调 C，再回放被覆盖的两条指令：
;     0x0809C3A0  adds r5, r0, #0
;     0x0809C3A2  movs r1, #0x2D
;   C 只碰 BG3 map（0x0600E000）、不返回 r0，r0 用 push/pop 保住；r4..r11
;   由 AAPCS 保证。
.org 0x0809C3A0
    bl SummaryPanel_Tramp
.org 0x081B5110
SummaryPanel_Tramp:
    push {r0, lr}
    ldr r3, =(SummaryPanel_ExtendBg3 | 1)
    bl SummaryPanel_via
    pop {r0}
    pop {r3}                ; r3 = 0x0809C3A4（续跑地址）
    add r5, r0, #0          ; 回放 0x0809C3A0
    mov r1, #0x2D           ; 回放 0x0809C3A2
    bx r3
SummaryPanel_via:
    bx r3
.pool

; 跳板放在 0x081B50F0（EggNameCopy 已停用后的空闲 8B 槽）。
; ★★ 不能放 0x081B50D8：那里是战斗 NickSlot2_Tramp（0x0811C7AA 的取名字入口，
;    契约 r0=mon / r1=2 / r2=dst）。279c0af 曾把本跳板放在 0x081B50D8，
;    覆盖了 NickSlot2_Tramp，导致战斗菜单名用错契约（r1=2 当 dst）→ 软重置
;    （BUG-33）。0x081B50D8 必须留给 battle/hooks_origin.s 的 NickSlot2_Tramp。
.org 0x081B50F0
NickSummary_Tramp:
    ldr r3, =(GetMonNickname_Hook | 1)
    bx r3
.pool

; ★ 跳板必须用 r12，不能用 r3：本调用点 r3=top 是第 4 个参数。

; --- [S07] 页面开场任务结束后补画面板（2026-12-05）---
; 0x08077C3E 是任务派发器 0x08077C20 里 bl 任务函数之后的返回点：
;   0x08077C38 ldr r1,[r4]      ; r4 = 任务记录指针
;   0x08077C3A bl 0x081B12D8    ; 调任务函数
;   0x08077C3E ldrb r0,[r4,#6]  ; ← 本钩子覆盖这两条
;   0x08077C40 cmp r0,#0xff
;   0x08077C42 bne 0x08077C30
; 信息页任务 0x0809D7E4（page=1，记录 0x03004A80）会把 BG3 ty17..20
; 刷成棕色 0x0001；任务返回后按 r4 识别记录，补一次 SummaryPanel_ExtendBg3。
; 跳板放 0x081B5130：0x081B5110 的 SummaryPanel_Tramp（0x18 字节）之后、
; 0x081B51AC FontType1Map 之前的 0x00 空洞，原版/产物均已确认空。
.org 0x08077C3E
    bl SummaryTask_After_Tramp
.org 0x081B5130
SummaryTask_After_Tramp:
    push {lr}
    mov r0, r4
    ldr r3, =(SummaryTask_After | 1)
    bl SummaryTask_via
    pop {r3}                ; r3 = 0x08077C42
    ldrb r0, [r4, #6]       ; 回放 0x08077C3E
    cmp r0, #0xff           ; 回放 0x08077C40
    bx r3
SummaryTask_via:
    bx r3
.pool
