@ =============================================================================
@ NickCopy_entry.s — 通用「复制昵称」函数：用 species 查新表写完整中文名
@
@ ── 目标函数（原版实测反汇编）────────────────────────────────────────────
@   0x0806B364  push {r4, lr}
@   0x0806B366  adds r4, r1, #0      ; r4 = dst（第 2 参数）
@   0x0806B368  movs r1, #2          ; MON_DATA_NICKNAME
@   0x0806B36A  adds r2, r4, #0      ; r2 = dst
@   0x0806B36C  bl   0x08039F24      ; GetMonData(mon, 2, dst)
@   0x0806B370  adds r0, r4, #0
@   0x0806B372  bl   0x08004290      ; StringCopyN(dst, ?) 或 StringGetEnd10
@   0x0806B376  pop  {r4}
@   0x0806B378  pop  {r1}
@   0x0806B37A  bx   r1
@
@ 调用者 33 处（全 ROM 实测），其中 0x0811D164 / 0x0811D3B2 属于
@ BattleStringExpandPlaceholders 一族，正是战斗对话框 `\0F`（B_TXT_BUFF3）
@ 等占位符取名字的路径。血条框 / 遭遇文本另有专用 hook，不经过这里。
@
@ ── 为什么在这里修 ────────────────────────────────────────────────────
@ 进入本函数时：r0 = mon 指针，r1 = dst（目标缓冲）
@   注意：r2 此时**尚未设置**（0x0806B36A 才 adds r2,r4）。
@   所以不能直接复用 NickSlot_Hook（它读 r2 当 dst）。
@ 做法与 NickSlot 完全一致，只是 dst 取 r1：
@   species = GetMonData(mon, 11, tmp)
@   src = 0x089CA354 + species*24   （中文名表，自带 FF）
@   逐字节拷到 dst，遇 FF 停
@ 存档不碰（与 MonName_HealthboxCopy / NickSlot 同一原则）。
@
@ ── 返回值契约 ────────────────────────────────────────────────────────
@ 原函数 `pop {r1}; bx r1` 直接返回，无返回值约定（调用者不读 r0）。
@ 我们保持同样行为：恢复现场后直接 bx lr。
@
@ ── 铁律 ──────────────────────────────────────────────────────────────
@ 所有 ldr r3, =0x08xxxxxx 必须 |1（Thumb 位）。
@ =============================================================================

    .cpu arm7tdmi
    .text
    .align 2
    .thumb
    .syntax unified

    .global NickCopy_Hook
    .thumb_func
    .type NickCopy_Hook, %function

NickCopy_Hook:
    push {r4, r5, r6, lr}
    sub  sp, #32                @ GetMonData 解字段用的局部缓冲

    adds r4, r0, #0             @ r4 = mon
    adds r5, r1, #0             @ r5 = dst（本函数第 2 参数）
    mov  r6, r9                 @ ★ 2026-11-27：必须保存/恢复 r9。
                                @   上次没保护 r9 导致整机卡死（battle_kill
                                @   step=52 等 0x04000000 超时 900 帧）：
                                @   GetMonData 会经过 C 代码，r9 是 callee-saved，
                                @   但我们是直接 bx 进它的、绕过了编译器序言，
                                @   原函数 0x0806B364 本身不碰 r9，所以必须由
                                @   hook 自己原样带出去。与 NickSlot_Hook 同做法。

    @ ① species = GetMonData(mon, 11, tmp)
    adds r0, r4, #0
    movs r1, #11
    add  r2, sp, #0
    ldr  r3, =0x08039F25        @ ★ |1
    bl   _Nc_bx_r3

    @ ② 范围检查 1..411（412 = 206<<1）
    cmp  r0, #1
    blt  _Nc_fallback
    movs r1, #206
    lsls r1, r1, #1
    cmp  r0, r1
    bge  _Nc_fallback

    @ ③ src = 0x089CA354 + species*24
    ldr  r3, =0x089CA354
    lsls r1, r0, #1
    adds r1, r1, r0             @ species*3
    lsls r1, r1, #3             @ species*24
    adds r3, r3, r1

    @ ④ 逐字节拷到 dst，遇 FF 停（含 FF），上限 24B 防越界
    movs r1, #0
_Nc_copy:
    cmp  r1, #24
    bge  _Nc_done
    ldrb r0, [r3, r1]
    strb r0, [r5, r1]
    adds r1, #1
    cmp  r0, #255
    bne  _Nc_copy
    b    _Nc_done

_Nc_fallback:
    @ 原逻辑：GetMonData(mon, 2, dst)
    adds r0, r4, #0
    movs r1, #2
    adds r2, r5, #0
    ldr  r3, =0x08039F25        @ ★ |1
    bl   _Nc_bx_r3

_Nc_done:
    mov  r9, r6                 @ ★ 恢复 r9（与入口 mov r6, r9 配对）
    add  sp, #32
    pop  {r4, r5, r6}
    pop  {r0}
    bx   r0

_Nc_bx_r3:
    bx   r3

    .align 2
    .size NickCopy_Hook, .-NickCopy_Hook
