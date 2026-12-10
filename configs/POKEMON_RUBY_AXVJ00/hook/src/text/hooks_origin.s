; =============================================================================
; src/text/hooks_origin.s — 文本引擎 ROM 订址桩（armips 专用，main.asm include）
; 逻辑侧: src/text/entry.s（EngineEntry 跳板）+ PrintNextChar_hook.c（串页渲染器）
; ID: P01（docs/PATCHES_INVENTORY.md）
;
; 2026-11-11 重写：
;   - 文件名按 README §3.2 与其他域统一为复数 hooks_origin.s（旧 hook_origin.s 作废）；
;   - 引擎改为纯函数 tile 网格：F7 00 统一协议、零运行时分配；
;     相关桩（P02/P04/P05/P24 等）早已移除，此处不再有第二处订址。
;
; 全 ROM 只此一处 hook：PrintNextChar@0x080032F8 整函数接管。
; 只盖 8B（ldr + bx + pool）；0x08003300 起的原指令保持原样，
; entry.s 的 PrintNextChar_Origin 回放序言后可续跑（当前引擎不调用，见设计 §5.1 D）。
; =============================================================================

; --- [P01] 全面接管：原生 PrintNextChar 整函数替换 ---
; pokeruby: src/text.c PrintNextChar()；AXVJ @0x080032F8（含 FA-FF 控制码跳表）。
; 原版字节: 70 b5 82 b0 04 1c ...（push {r4,r5,lr} / sub sp,#8 / adds r4,r0,#0）
; r0=win 按 AAPCS 原样进 C；r1 为 caller-saved 可作转跳暂存。
; 返回值契约：可印=1 / FF=0 / FA·FB·FD·FE=2 / FC=子结果。
; 回滚: 删除本节即恢复原版。
.org PrintNextChar
    ldr r1, =(JP2CHS_Entry | 1)
    bx r1
.pool

; --- [P01b] 文本源映射：Menu_PrintText @0x0806F16C 入口 ---
; save 场景玩家名经 Menu_PrintText 打印。本槽只做纯指针替换：
; r1 命中预设名表项地址或整串日文名时换成 pin 区中文串，其余原样返回。
; 绝不调用 TrainerName_RewriteInPlace（会改共享 EWRAM 缓冲，实测全屏损坏）。
; 原版前 8B: push {r4,r5,lr} / sub sp,#4 / adds r5,r0,#0 / adds r3,r1,#0
; 桩重放前 4 条并回 0x0806F174；回滚: 删除本节即恢复原版。
.org 0x0806F16C
    ldr r3, =(TextSource_MenuPrintText_Entry | 1)
    bx r3
.pool

; --- [P01c] 活跃窗口登记：InitTextPrinter @0x08002C68 ---
; 只改 0x08002C6A 的 4B（原 mov r6,r9 / mov r5,r8）为 bl 到跳板；
; 0x08002C68 的 push {r4,r5,r6,lr} 保持原样，调用者返回地址先入栈。
; 不能改 0x08002C68：那里 r1=text / r2=tileData / r3=left 都是活入参，
; 任何 ldr r1,=hook 都会把 text 指针写坏（实测窗口 +0x10 = 0x08800019）。
; 跳板放 0x081B5180：原版 355B 连续 0x00 空洞内，party 跳板止于 0x081B517B，
; FontType1Map 数据起于 0x081B519F，中间这段未被任何 .org 占用。
; 跳板保存 r0-r3 后经 ROM thunk 0x081B12DE 调 C，再重放两条 mov 回 0x08002C6E。
; 跳回地址必须用 r4：r3 是 left 入参（0x08002CA6 会 strb r3,[r0,#0x1A]），
; 用 r3 跳会把 cursorX 写成跳转地址低字节（实测 0x6F）。
; 回滚: 删除本节即恢复原版。
.org 0x08002C6A
    bl TextTile_Hook_Tramp
.org 0x081B5180
TextTile_Hook_Tramp:
    push {r0, r1, r2, r3}
    ldr  r3, =(TextTile_Register | 1)
    bl   0x081B12DE
    pop  {r0, r1, r2, r3}
    mov  r6, r9
    mov  r5, r8
    ldr  r4, =0x08002C6F       ; 回 0x08002C6E 的 push {r5,r6}；r4 可借
    bx   r4
    .pool
