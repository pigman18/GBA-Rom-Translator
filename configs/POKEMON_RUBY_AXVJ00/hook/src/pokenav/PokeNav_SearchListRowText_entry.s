@ game.bin: pokenav search list row print @ 0x080EBCEE
@ 原版两条：adds r0,r5,#0 / movs r1,#0xd；随后 bl Menu_PrintText。
@ 本桩先按 r5 行缓冲做中文名补位，再回放两条并回 0x080EBCF2。
    .cpu arm7tdmi
    .syntax unified
    .thumb
    .text
    .align 2

    .global PokeNav_SearchListRowText_Hook
    .thumb_func
    .type PokeNav_SearchListRowText_Hook, %function
    .extern PokeNav_SearchListRowText_Hook_C

PokeNav_SearchListRowText_Hook:
    push {r2}                 @ 保留 top（r2 在 0x080EBCEC 已算好）
    adds r0, r5, #0           @ buf = struct+offset
    bl   PokeNav_SearchListRowText_Hook_C
    pop  {r2}

    /* 回放 0x080EBCEE / 0x080EBCF0 */
    adds r0, r5, #0
    movs r1, #0xd

    ldr  r3, =(0x080EBCF2 | 1)
    bx   r3

    .pool
    .size PokeNav_SearchListRowText_Hook, .-PokeNav_SearchListRowText_Hook
