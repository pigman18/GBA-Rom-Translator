; =============================================================================
; src/pokenav/hooks_origin.s — 领航员复杂钩子 ROM 订址桩（armips 专用）
; ID: P30 tip / P32 列表行 / P33 详情清底 / P34 红条
; 注意：P31 左侧 bg 已改为 grid_bg 按 tpl@0x081BB7B4 透明，无 ROM 订址、无 .bss 锁
; =============================================================================

; --- [P30] 主菜单 tip：BlankWindowRect 后 Menu_PrintText(str,4,17) ---
; AXVJ @ 0x080EA6C8（r0=kind, r1=index）
.org PokeNav_PrintMenuTip
    ldr r3, =(PokeNav_PrintMenuTip_Hook | 1)
    bx r3
.pool

; --- [P32] 训练家之眼列表行：像素列垫 class 后再拼 name ---
; AXVJ @ 0x080F228C（r0=dest, r1=index）
.org PokeNav_TrainerEye_FormatListLine
    ldr r3, =(PokeNav_TrainerEye_FormatListLine_Hook | 1)
    bx r3
.pool

; --- [P33] 训练家之眼进详情：Blank 列表/左栏残墨后拆说明指针---
; AXVJ @ 0x080EBF9C
.org PokeNav_TrainerEye_DetailEnter
    ldr r3, =(PokeNav_TrainerEye_DetailEnter_Hook | 1)
    bx r3
.pool

; --- [P34] 训练家之眼红条标题 DMA 路径（EF558）---
.org PokeNav_TrainerEye_PrintTitle
    ldr r3, =(PokeNav_TrainerEye_PrintTitle_Hook | 1)
    bx r3
.pool

; --- [P34b] 红条标题精灵路径（EF43C，详情实测）---
.org PokeNav_TrainerEye_PrintTitleSprite
    ldr r3, =(PokeNav_TrainerEye_PrintTitleSprite_Hook | 1)
    bx r3
.pool

; --- [P35] 进详情跳过列表行重画（0x080EC364 仅 F23FC 一处调用）---
.org PokeNav_TrainerEye_SkipListRow
    ldr r3, =(PokeNav_TrainerEye_SkipListRow_Hook | 1)
    bx r3
.pool

; --- [P36] 列表重画前 Blank 右栏（退详情后红标签残墨：作/持/自）---
.org PokeNav_TrainerEye_ListRedraw
    ldr r3, =(PokeNav_TrainerEye_ListRedraw_Hook | 1)
    bx r3
.pool

; --- [P35b] 进详情 case4 跳过左栏统计重画（bl EC2E0 → 双 nop）---
.org PokeNav_TrainerEye_DetailCase4Left
    nop
    nop
; 详情行距：0x080EC060 为 line*2(=16px)。GDB 证实 12px 奇数行 phase=4 叠墨；Middle 同；保持 16px。

; --- [P45] 查找列表/详情第一行名字：sub_80F6514 中文化 ---
; 原版 @0x080EF696：lsls r0,r0,#0x10 / lsrs r6,r0,#0x10（species → r6）
; entry.s 重放两条指令，再以 dest(sb)/species(r6) 调 C，回 0x080EF69A。
; 跳板 0x081B50A0 是 NickCopy_Tramp(0x081B50A8) 前的 8B 空洞。
.org PokeNav_SearchName
    bl PokeNav_SearchName_Stub
.org PokeNav_SearchName_Stub
    ldr r3, =(PokeNav_SearchName_Hook | 1)
    bx r3
.pool

; --- [P46] 查找详情第二行：盒子名 → 中文种族名 ---
; 原版 @0x080EB488：bl Menu_PrintText(unk88E9[index], 13, 3)
; entry.s 用 r4=index 取 unkD1D6[index] 的 species，查中文名后自己调用
; Menu_PrintText；species 无效时回落原 unk88E9 缓冲。只替换打印源。
; 跳板 0x081B5054 是 0x081B504C trampoline(8B) 与 0x081B5060 之间的空洞。
.org PokeNav_SearchDetailLine
    bl PokeNav_SearchDetailLine_Stub
.org PokeNav_SearchDetailLine_Stub
    ldr r3, =(PokeNav_SearchDetailLine_Hook | 1)
    bx r3
.pool

; --- [P48] 查找详情第一行：中文名补到 72px（性别/Lv 右移）---
; 原版 @0x080EB442：bl Menu_PrintText(unk882D[index], 13, 1)
; entry.s 重建行缓冲后自己调用 Menu_PrintText，回 0x080EB446。
; 跳板 0x081B50C0 是 0x081B50B8 与 0x081B50C8 之间的 8B 全零空洞。
.org PokeNav_SearchDetailName
    bl PokeNav_SearchDetailName_Stub
.org PokeNav_SearchDetailName_Stub
    ldr r3, =(PokeNav_SearchDetailName_Hook | 1)
    bx r3
.pool

; --- [P47] 查找列表行：中文名补到原固定列 ---
; 列表行函数 0x080EBCB4 在 Menu_PrintText 前（0x080EBCEE）接管。
; r5 = 行缓冲；中文 F7 名补到 48px（3 字补 12px 空白字模，4 字不补），
; 跳过原 1 字节分隔，再接 FC05 性别/等级尾巴。日文/非 F7 名原样放行。
.org PokeNav_SearchListRowText
    bl PokeNav_SearchListRowText_Stub
.org PokeNav_SearchListRowText_Stub
    ldr r3, =(PokeNav_SearchListRowText_Hook | 1)
    bx r3
.pool
