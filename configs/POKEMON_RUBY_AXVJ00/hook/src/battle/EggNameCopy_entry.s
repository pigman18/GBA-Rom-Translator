@ =============================================================================
@ EggNameCopy_entry.s — 解除「蛋」名字的 5 字节硬上限
@
@ ── 为什么要它 ──────────────────────────────────────────────────────
@ GetMonData(mon, MON_DATA_NICKNAME) 在 mon+0x13 的 bit0 = 1（isBadEgg）时
@ 走「蛋」分支，直接拷一条写死的串（不是 nickname 字段）。
@
@ 反汇编 0x0803A1AC（field=2 的 handler）：
@
@   0x803A1AC  mov  r0, sb
@   0x803A1AE  ldrb r1, [r0, #0x13]   ; mon+0x13
@   0x803A1B0  movs r0, #1
@   0x803A1B2  ands r0, r1            ; bit0 = isBadEgg
@   0x803A1B4  cmp  r0, #0
@   0x803A1B6  beq  0x803A1D0         ; 0 -> 常规 nickname 分支（拷 10B）
@   ↓ 蛋分支
@   0x803A1B8  movs r4, #0            ; i = 0
@   0x803A1BA  ldr  r2, [pc, #0x10]   ; r2 = 蛋串指针
@   0x803A1BC  adds r0, r7, r4        ; dst = out + i
@   0x803A1BE  adds r1, r4, r2
@   0x803A1C0  ldrb r1, [r1]
@   0x803A1C2  strb r1, [r0]
@   0x803A1C4  adds r4, #1
@   0x803A1C6  cmp  r4, #4            ; ★★ 只拷 5 字节（日文专用硬上限）
@   0x803A1C8  bls  0x803A1BC
@   0x803A1CA  b    0x803A212
@   0x803A212  adds r1, r7, r4
@   0x803A214  movs r0, #0xff
@   0x803A216  strb r0, [r1]          ; dst[i] = FF 收尾
@   0x803A218  b    0x803A558
@
@ ── 原版为什么够 ────────────────────────────────────────────────────
@ 原版蛋串 0x083DCACC = `ダメタマゴ`
@   91 72 60 6f 8b ff    = 5 个假名(5B) + FF
@   拷 5 字节恰好装完，FF 由 0x803A212 补，正确。
@
@ ── 我们这版为什么坏 ────────────────────────────────────────────────
@ 0x083DCACC 译成「坏蛋」，redirect 到 0x0956E4B0：
@   f7 00 05 42 | f7 00 02 ee | ff   = 2 个汉字(8B) + FF
@   只拷前 5 字节 = `f7 00 05 42 f7`
@     ↑「坏」完整，↑ 第二字只剩悬空的 F7 前缀
@   ⇒ 画面渲染成「坏手」，且因为这只怪一直是坏蛋，**永久存留**。
@
@ 实测证据（GDB run 20261130T181555，断点 0x08042440 dump gBattleMons）：
@   mon=0x030044F0  +13=07 (bit0=1)  ← 蛇纹熊 Lv12，坏蛋标记
@   mon=0x03004290  +13=02 (bit0=0)  ← 正常
@   mon=0x030042F4  +13=02 (bit0=0)  ← 正常
@   出问题的这只 src 缓冲 = `f7 00 05 42 f7 ff ...`
@
@ ── 修法 ────────────────────────────────────────────────────────────
@ 把「拷满 5 字节」改成「遇 FF 即停」，与 StrEndUnlim 同一思路。
@ 新逻辑从 0x803A1C6 接替（此时 r2=串指针, r7=dst, r4=已拷 1 字节）：
@   继续逐字节拷，遇 FF 停；然后跳回 0x803A212，由原版写 FF 收尾。
@
@ 安全性：蛋串来自 redirect 后的新副本，自带 FF；输出缓冲最坏 8 字节，
@ 远小于 gDisplayedStringBattle 的余量。
@
@ ── 铁律 ────────────────────────────────────────────────────────────
@ 所有 ldr r3, =0x08xxxxxx 必须 |1（Thumb 位）。
@ 进入本 hook 时 r2/r7/r4 均为活跃值，跳回前不能破坏它们。
@ =============================================================================

    .cpu arm7tdmi
    .text
    .align 2
    .thumb
    .syntax unified

    .global EggNameCopy
    .thumb_func
    .type EggNameCopy, %function

@ 兜底上限：蛋串正常最长 8 字节（2 汉字）+ FF。取 32 留足余量，
@ 只为防坏指针把输出缓冲写穿，正常数据不会触发。
.equ EGG_SAFETY_CAP, 32

EggNameCopy:
    @ 进入：r2 = 蛋串基址, r7 = dst 基址, r4 = 已拷字节数(1)
    @ 原版循环体 0x803A1BC..0x803A1C4 已跑完第一轮，dst[0] 已写。
    @ 这里从 r4 继续，**遇 FF 不拷贝**，交给 0x803A212 补写，
    @ 与原版「拷 N 字节后补 FF」语义完全一致。
_Eg_loop:
    cmp  r4, #EGG_SAFETY_CAP   @ 兜底：防坏指针把缓冲写穿
    bge  _Eg_done
    adds r1, r4, r2            @ r1 = &src[i]
    ldrb r1, [r1]              @ r1 = 源字节
    cmp  r1, #0xFF             @ 到结尾？
    beq  _Eg_done              @ 是 -> 不拷，让 0x803A212 补 FF
    adds r0, r7, r4            @ r0 = &dst[i]
    strb r1, [r0]              @ 写出
    adds r4, #1                @ i++
    b    _Eg_loop

_Eg_done:
    @ 落回原版收尾 0x803A212：dst[r4] = FF，然后用 r4 继续后续流程
    ldr  r3, =0x0803A213       @ ★ |1
    bx   r3

    .align 2
    .size EggNameCopy, .-EggNameCopy
