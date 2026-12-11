@ game.bin: pokenav search detail first line @ 0x080EB442
@ 原版：bl Menu_PrintText(unk882D[index], 13, 1)（r0=buf, r1=13, r2=1）。
@ 现改为先重建行缓冲（中文名补到 72px），再自己调用 Menu_PrintText，
@ 返回 0x080EB446 继续画 Lv 固定图标。
@
@ 入口寄存器：r0=buf（unk882D[index]）、r1=13、r2=1；
@   r4=index（0x080EB478 之后还要用，C 函数保证保留）、r5=pokenav blk（0x080EB446 立即要用）。
@ Menu_PrintText 返回后 r0-r3 为 caller-saved 废值，r4/r5 不变。
    .cpu arm7tdmi
    .syntax unified
    .thumb
    .text
    .align 2

    .global PokeNav_SearchDetailName_Hook
    .thumb_func
    .type PokeNav_SearchDetailName_Hook, %function
    .extern PokeNav_SearchDetailName_Hook_C

@ Menu_PrintText @0x0806F16C；与 game.h 的宏同源，改地址时两处一起改。
.equ SD_MENU_PRINT_TEXT, 0x0806F16C
@ 原版 bl 的返回点（0x080EB446）。
.equ SD_RETURN, 0x080EB446

PokeNav_SearchDetailName_Hook:
    push {r5, lr}             @ 8B，保持栈对齐
    adds r5, r0, #0           @ r5 = buf
    bl   PokeNav_SearchDetailName_Hook_C   @ 原地重建 buf（名字补到 72px）
    adds r0, r5, #0           @ 重建后的 buf
    movs r1, #13              @ 原版 left
    movs r2, #1               @ 原版 top
    ldr  r3, =(SD_MENU_PRINT_TEXT | 1)
    bl   PokeNav_SearchDetailName_BxR3
    pop  {r5}                 @ 恢复 blk
    pop  {r3}                 @ 丢弃压入的 lr（原函数结尾从栈恢复自己的 lr）
    ldr  r3, =(SD_RETURN | 1)
    bx   r3                   @ 回 0x080EB446，继续固定图标等

@ 本地的 bx r3 小桩：不能 bl ROM 的 thunk —— game.bin 在 0x08800000，
@ 与 ROM 低地址相距约 7MB，超过 Thumb bl 的 ±4MB。
PokeNav_SearchDetailName_BxR3:
    bx   r3
    nop

    .pool
    .size PokeNav_SearchDetailName_Hook, .-PokeNav_SearchDetailName_Hook
