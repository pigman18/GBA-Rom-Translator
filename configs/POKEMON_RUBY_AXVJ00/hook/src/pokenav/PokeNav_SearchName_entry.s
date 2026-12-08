@ game.bin: pokenav search list/detail name @ 0x080EF696
@ 原版两条：lsls r0,r0,#0x10 / lsrs r6,r0,#0x10（species → r6）。
@ 完成后回 0x080EF69A，原函数继续拼性别/等级。
    .cpu arm7tdmi
    .syntax unified
    .thumb
    .text
    .align 2

    .global PokeNav_SearchName_Hook
    .thumb_func
    .type PokeNav_SearchName_Hook, %function
    .extern PokeNav_SearchName_Hook_C

PokeNav_SearchName_Hook:
    push {lr}
    lsls r0, r0, #16          @ 重放 0x080EF696
    lsrs r6, r0, #16          @ 重放 0x080EF698；r6 = species
    mov  r0, sb               @ dest = unk8829[index]
    adds r1, r6, #0           @ species（r1=r6；低寄存器 mov 在 v4T 不可用）
    bl   PokeNav_SearchName_Hook_C
    pop  {r3}
    bx   r3                   @ 回 0x080EF69A

    .pool
    .size PokeNav_SearchName_Hook, .-PokeNav_SearchName_Hook
