@ game.bin: pokenav search list row print @ 0x080EBCEE
@ 原版两条：adds r0,r5,#0 / movs r1,#0xd；随后 bl Menu_PrintText（0x080EBCF2）。
@
@ 本桩只作用于「查找列表行」这一个入口，做两件事：
@   1) 按 r5 行缓冲做中文名补位（PokeNav_SearchListRowText_Hook_C，原有逻辑）；
@   2) 用「注入式落址」打印本行：字模写进本界面专属 tile 池，
@      不走引擎 tm1 网格的 (行号&7) 分段。
@      本界面行距 24px，8 行的行号 = 0,2,3,5,6,8,9,11，网格只有 8 段，
@      第 6 行与第 1 行、第 7/8 行与第 3 行同段而互相覆盖（BUG-49）。
@      专属池由界面 hook 指定（见 PokeNav_SearchListRowText_hook.c），
@      引擎本身不认识任何窗口/场景。
@
@ 为什么自己调用 Menu_PrintText：注入必须「打印前开启、打印后关闭」，
@ 原版 bl 之后才回到 0x080EBCF6，桩拿不到打印结束的时机。
@ 这里自己 bl，然后跳到 0x080EBCF6（原 bl 的返回点），跳过原版那条 bl。
@ Menu_PrintText 返回后 r0-r3 为 caller-saved 废值，r4-r7 不变，直接续跑安全。
@
@ 入口寄存器（0x080EBCEE 处）：
@   r5 = 行缓冲（blk + 0x878C）   r2 = top（0x080EBCEA 已算好，= r6）
@   r4 = 0
    .cpu arm7tdmi
    .syntax unified
    .thumb
    .text
    .align 2

    .global PokeNav_SearchListRowText_Hook
    .thumb_func
    .type PokeNav_SearchListRowText_Hook, %function
    .extern PokeNav_SearchListRowText_Hook_C
    .extern PokeNav_SearchListRowText_Inject
    .extern TextTile_InjectEnd

@ Menu_PrintText @0x0806F16C（game.h: ADDR_MENU_PRINT_TEXT）。汇编不包含 game.h，
@ 这里写数值；与 game.h 的宏同源，改地址时两处一起改。
.equ SL_MENU_PRINT_TEXT, 0x0806F16C
@ Menu_PrintText 返回点（原版 bl 0x0806F16C 的下一条）
.equ SL_RETURN, 0x080EBCF6

PokeNav_SearchListRowText_Hook:
    push {r2-r7, lr}          @ 行缓冲 r5、top(r2/r6) 与调用者寄存器

    adds r0, r5, #0           @ buf
    bl   PokeNav_SearchListRowText_Hook_C     @ 中文名补到 48px（原有逻辑）

    @ ---- 注入参数：按 top 算行序号并开启专属池 ----
    @ 用 r6 而不是 r2：r0-r3 是 caller-saved，上面 bl C 之后 r2 已被破坏；
    @ r5/r6 是 callee-saved（C 函数保证保留）。原版 0x080EBCBE 算出 r6 = top，
    @ 0x080EBCEA 再取 r2 = r6 & 0xFF，两者低 8 位相同（C 侧再截一次低 8 位）。
    adds r0, r6, #0           @ top
    adds r1, r5, #0           @ 行缓冲：注入函数只对 F7 中文名的行开启
    bl   PokeNav_SearchListRowText_Inject

    @ ---- 自己调用 Menu_PrintText(buf, left=13, top) ----
    @ 用 r6 而不是 r2：r0-r3 是 caller-saved，上面两次 bl C 之后 r2 已被破坏；
    @ r6 是 callee-saved（C 函数保证保留），其值是原函数 0x080EBCBE 算出的 top。
    adds r0, r5, #0
    movs r1, #13
    adds r2, r6, #0           @ top
    ldr  r3, =(SL_MENU_PRINT_TEXT | 1)
    bl   PokeNav_SearchListRowText_BxR3   @ 调用 Menu_PrintText(r0,r1,r2)

    bl   TextTile_InjectEnd   @ 打印结束，关闭注入（恢复引擎默认落址）

    pop  {r2-r7}              @ 恢复调用者寄存器；r5=行缓冲、r6=top 原值还给原函数
    pop  {r3}                 @ r3 = 进入时的 lr（此处不用，丢弃以保持栈平衡）
    ldr  r3, =(SL_RETURN | 1)
    bx   r3                   @ 回 0x080EBCF6，跳过原版 bl Menu_PrintText

@ 本地的 bx r3 小桩：不能 bl ROM 的 0x081B12DE —— game.bin 在 0x08800000，
@ 与 ROM 低地址相距约 7MB，超过 Thumb bl 的 ±4MB，bl 会被截断跳到错误位置
@ （2026-12-10 实测：bl 后卡死，bot 报 emulator stalled）。
PokeNav_SearchListRowText_BxR3:
    bx   r3
    nop

    .pool
    .size PokeNav_SearchListRowText_Hook, .-PokeNav_SearchListRowText_Hook
