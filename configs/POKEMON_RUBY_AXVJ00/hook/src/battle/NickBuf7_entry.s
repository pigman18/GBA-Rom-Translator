@ =============================================================================
@ NickBuf7_entry.s — B_BUFF_MON_NICK（type 7）：用 species 查中文名表
@
@ ── 目标（原版实测，静态反汇编）────────────────────────────────────────
@ 0x0811CA66  type 7 分支（= B_BUFF_MON_NICK，battle_message.h:74）
@   0x811CA68  ldrb r0, [r4, #1]      ; bank
@   0x811CA6A  bl   0x807584C         ; GetBattlerSide 判定
@   0x811CA72  bne  0x811CA8C         ; 敌方走另一条
@   0x811CA74  ldrb r1, [r4, #2]      ; slot
@   0x811CA76  movs r0, #0x64
@   0x811CA78  muls r0, r1, r0        ; slot*100
@   0x811CA7A  ldr  r1, [pc]          ; gPlayerParty
@   0x811CA7C  adds r0, r0, r1        ; r0 = &gPlayerParty[slot]
@   0x811CA7E  movs r1, #2            ; MON_DATA_NICKNAME
@   0x811CA80  adds r2, r6, #0        ; dst = r6
@   0x811CA82  bl   0x8039F24         ; ← ★ 我方替换点
@   0x811CA86  b    0x811CA9E
@   ...
@   0x811CA96  movs r1, #2
@   0x811CA98  adds r2, r6, #0
@   0x811CA9A  bl   0x8039F24         ; ← ★ 敌方替换点
@   0x811CA9E  adds r0, r6, #0        ; 后续 StringGetEnd10(dst)
@
@ ── 动态证据 ──────────────────────────────────────────────────────────
@ RAM 快照 080.ram.bin 的 gDisplayedStringBattle(0x0202362C)：
@   96 5c 84 ae 73 | f7 00 03 0b | fe | f7 00 10 d4 | 00 | 攻 | 击 | 3c | ff
@   = バシャーモ + 的 + \n + 抓 + 空格 + 攻击!
@ ⇒ 「抓攻击」那句的名字就是这里填的日文，必须换中文名表。
@
@ ── 契约 ──────────────────────────────────────────────────────────────
@ 进入：r0 = mon, r1 = 2, r2 = dst(r6)
@ 退出：无返回值要求（0x811CA9E 会 adds r0,r6 再调 StringGetEnd10）。
@ 只替换 bl 那一条，栈/寄存器由原函数管理（吸取 0x0806B364 覆盖入口
@ 导致栈错乱卡死的教训）。
@ =============================================================================

    .cpu arm7tdmi
    .text
    .align 2
    .thumb
    .syntax unified

    .global NickBuf7_Hook
    .thumb_func
    .type NickBuf7_Hook, %function

NickBuf7_Hook:
    push {r4, r5, r6, lr}
    sub  sp, #32

    adds r4, r0, #0             @ r4 = mon
    adds r5, r2, #0             @ r5 = dst

    @ ① species = GetMonData(mon, 11, tmp)
    adds r0, r4, #0
    movs r1, #11
    add  r2, sp, #0
    ldr  r3, =0x08039F25        @ ★ |1
    bl   _N7_bx_r3

    @ ② 范围 1..411
    cmp  r0, #1
    blt  _N7_fallback
    movs r1, #206
    lsls r1, r1, #1
    cmp  r0, r1
    bge  _N7_fallback

    @ ③ src = 0x09EB0AF4 + species*24
    ldr  r3, =0x09EB0AF4
    lsls r1, r0, #1
    adds r1, r1, r0
    lsls r1, r1, #3
    adds r3, r3, r1

    @ ④ 拷到 dst，遇 FF 停
    movs r1, #0
_N7_copy:
    cmp  r1, #24
    bge  _N7_done
    ldrb r0, [r3, r1]
    strb r0, [r5, r1]
    adds r1, #1
    cmp  r0, #255
    bne  _N7_copy
    b    _N7_done

_N7_fallback:
    adds r0, r4, #0
    movs r1, #2
    adds r2, r5, #0
    ldr  r3, =0x08039F25
    bl   _N7_bx_r3

_N7_done:
    add  sp, #32
    pop  {r4, r5, r6}
    pop  {r0}
    bx   r0

_N7_bx_r3:
    bx   r3

    .align 2
    .size NickBuf7_Hook, .-NickBuf7_Hook
