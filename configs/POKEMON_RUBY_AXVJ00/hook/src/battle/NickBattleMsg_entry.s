@ =============================================================================
@ NickBattleMsg_entry.s — 战斗消息取昵称：用 species 查中文名表
@
@ ── 目标（原版实测反汇编 0x0806B364）──────────────────────────────────
@   0x0806B364  push {r4, lr}
@   0x0806B366  adds r4, r1, #0      ; r4 = dst（第 2 参数）
@   0x0806B368  movs r1, #2          ; MON_DATA_NICKNAME
@   0x0806B36A  adds r2, r4, #0      ; r2 = dst
@   0x0806B36C  bl   0x08039F24      ; ← ★ 只替换这一条
@   0x0806B370  adds r0, r4, #0
@   0x0806B372  bl   0x08004290      ; StringGetEnd10(dst)
@   0x0806B376  pop  {r4}
@   0x0806B378  pop  {r1}
@   0x0806B37A  bx   r1
@
@ ── 为什么只替换 0x0806B36C，不动函数入口（血泪教训）──────────────────
@ 2026-11-27 我先试过覆盖入口 0x0806B364（bl NickCopy_Hook），结果**整机卡死**
@ （battle_kill step=52 等 0x04000000 超时 900 帧，f=8206 两次复现）。
@ 根因：
@   bl 会把 lr 置为「下一条指令」= 0x0806B368，那是函数**体内**。
@   而入口的 `push {r4,lr}` 已被 bl 覆盖掉 ⇒ 栈上少了 8 字节。
@   hook 里 bx lr 回到 0x0806B368 继续跑，走到函数尾 `pop {r4} / pop {r1} /
@   bx r1` 时，从**没 push 过的栈**取值 ⇒ r4 是垃圾、r1 是垃圾地址 ⇒ 跑飞。
@ ⇒ 正确做法：只替换中间那条 bl，栈由原函数自己 push/pop，绝不会错。
@   hook 返回后 0x0806B370 会自己 `adds r0, r4` 并调 StringGetEnd10(dst)
@   收尾（保证 FF 终止），中文名表自带 FF，两者兼容。
@
@ ── 进入 / 退出契约 ──────────────────────────────────────────────────
@ 进入：r0 = mon, r1 = 2, r2 = dst
@ 退出：无返回值要求（0x0806B370 会覆盖 r0）。保持 r4-r11 原值即可。
@
@ ── 为什么这是「バシャーモ」的真正来源 ────────────────────────────────
@ tools/pokeruby/src/battle_message.c:925 `case B_BUFF_MON_NICK`：
@   GetMonData(&gPlayerParty[...], MON_DATA_NICKNAME, dst)
@   StringGetEnd10(dst)
@ 与本函数体完全一致 ⇒ 战斗消息里的 `<FD 00>`（名字占位）由它填。
@ 存档昵称是日文（本项目铁律：存档绝不改成中文），所以这里必须换成
@ 「species → 中文名表 0x089CA354」，与 MonName_HealthboxCopy / NickSlot 同一套做法。
@
@ ── 铁律 ─────────────────────────────────────────────────────────────
@ 所有 ldr r3, =0x08xxxxxx 必须 |1（Thumb 位）。
@ =============================================================================

    .cpu arm7tdmi
    .text
    .align 2
    .thumb
    .syntax unified

    .global NickBattleMsg_Hook
    .thumb_func
    .type NickBattleMsg_Hook, %function

NickBattleMsg_Hook:
    push {r4, r5, r6, lr}
    sub  sp, #32                @ GetMonData 解字段的局部缓冲

    adds r4, r0, #0             @ r4 = mon
    adds r5, r2, #0             @ r5 = dst

    @ ① species = GetMonData(mon, 11, tmp)
    adds r0, r4, #0
    movs r1, #11
    add  r2, sp, #0
    ldr  r3, =0x08039F25        @ ★ |1
    bl   _Nb_bx_r3

    @ ② 范围 1..411（412 = 206<<1）
    cmp  r0, #1
    blt  _Nb_fallback
    movs r1, #206
    lsls r1, r1, #1
    cmp  r0, r1
    bge  _Nb_fallback

    @ ③ src = 0x089CA354 + species*24
    ldr  r3, =0x089CA354
    lsls r1, r0, #1
    adds r1, r1, r0             @ species*3
    lsls r1, r1, #3             @ species*24
    adds r3, r3, r1

    @ ④ 拷到 dst，遇 FF 停（含 FF），上限 24B（名表单元格宽度）
    movs r1, #0
_Nb_copy:
    cmp  r1, #24
    bge  _Nb_done
    ldrb r0, [r3, r1]
    strb r0, [r5, r1]
    adds r1, #1
    cmp  r0, #255
    bne  _Nb_copy
    b    _Nb_done

_Nb_fallback:
    @ 越界：走原逻辑 GetMonData(mon, 2, dst)
    adds r0, r4, #0
    movs r1, #2
    adds r2, r5, #0
    ldr  r3, =0x08039F25        @ ★ |1
    bl   _Nb_bx_r3

_Nb_done:
    add  sp, #32
    pop  {r4, r5, r6}
    pop  {r0}
    bx   r0

_Nb_bx_r3:
    bx   r3

    .align 2
    .size NickBattleMsg_Hook, .-NickBattleMsg_Hook
