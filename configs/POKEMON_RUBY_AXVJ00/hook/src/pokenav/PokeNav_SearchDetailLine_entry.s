@ game.bin: pokenav search detail second line @ 0x080EB488
@ 原版 bl Menu_PrintText(unk88E9[index], 13, 3)；现改为按 species 打中文种族名。
@ 入口：r4 = index，r0 = 原版第二行缓冲指针；返回 0x080EB48C。
    .cpu arm7tdmi
    .syntax unified
    .thumb
    .text
    .align 2

    .global PokeNav_SearchDetailLine_Hook
    .thumb_func
    .type PokeNav_SearchDetailLine_Hook, %function
    .extern PokeNav_SearchDetailLine_Hook_C

PokeNav_SearchDetailLine_Hook:
    push {lr}
    adds r1, r0, #0           @ fallback = 原 unk88E9[index]
    adds r0, r4, #0           @ index
    bl   PokeNav_SearchDetailLine_Hook_C
    pop  {r3}
    bx   r3                   @ 回 0x080EB48C

    .pool
    .size PokeNav_SearchDetailLine_Hook, .-PokeNav_SearchDetailLine_Hook
