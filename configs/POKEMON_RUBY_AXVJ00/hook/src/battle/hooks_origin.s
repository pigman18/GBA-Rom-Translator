; =============================================================================
; battle 域 hook 订址桩
; -----------------------------------------------------------------------------
; ★ 2026-11-24：P03 / P10 已全部撤销，恢复 origin 行为。
;
; 【撤销记录 —— 实测证据，不要重走】
;
; ■ P03「HP 条昵称遮罩 CpuSet 长度 32B → 24B」（原 0x08041760 / 0x08042620 /
;   0x08042C38 三处池 .word 0x04000006）—— **已撤销，保持原版 0x04000008**。
;   理由（静态反汇编 + 像素实测）：
;     1. 三个血条名字函数的 CpuSet 步进都是 `lsls rX, rY, #6` = 64B = 2 个 tile，
;        源固定 32B（GetHealthboxElementGfxPtr(0x2B)）。砍到 24B 会让 tile1
;        只写 3/4 —— 字模本身就不完整，不是「保护汉字上半」。
;     2. elem 0x2B 实测（日版 ROM 0x0868F140）：
;           行0-1 00000000 透明
;           行2   66666666  ┐
;           行3   77777777  │ 血条框底色渐变
;           行4   33333333  │
;           行5-7 22222222  ┘
;        它是「擦除格子的底色条」，不是空格字形。
;     3. 像素实测（battle_move_anim 20261124T093454 / 020.png）：
;        拷 24B 时名字只余 6 行墨迹；恢复 32B 后 8 行 —— 24B 确实在切残字模。
;
; ■ P10「战斗血条名字改用 species 查新表」（原计划 hook 0x08042430 GetMonData）
;   —— **已撤销**。理由：0x0804242E `mov r2, sp` 的 sp 是 sub_80451A0 的局部
;   nickname[10]（pokeruby src/battle_interface.c:1497），只有 10 字节，
;   写 12B 中文名会溢出压坏相邻局部变量。真正的显示串 dst 是
;   0x08042440 `StringCopy(gDisplayedStringBattle + 3, nickname)` 的目标。
;
; 【BUG-12 真实根因（已由权威源码 + 反汇编 + 像素三方确认）】
;   pokeruby src/battle_interface.c:1545-1616 sub_80451A0():
;     ① RenderTextHandleBold(ptr, gDisplayedStringBattle)   ← 我们的 12px 引擎
;     ② if (GetMonData(pkmn, MON_DATA_LANGUAGE) == 1 && !isEgg) {
;          while (*p != EOS) {
;            if (*p == EXT_CTRL_CODE_BEGIN) p += GetExtCtrlCodeLength(p[1]) + 1;
;            else { CpuCopy32(GetHealthboxElementGfxPtr(0x2B),
;                             ptr + 0x40 * i, 32); i++; p++; }
;          }
;        }
;        for (; i < 7; i++) 补空格
;   中文名 F7 00 hi lo（4B/字）在第 ② 段被当成 4 个独立字节 ⇒ 1 个汉字吃掉
;   4 次 i++，3 汉字 = 12 次 >> 上限 7 ⇒ 只画出前 7 块，后面被截断。
;
;   三个平行实现的循环次数来源不同（全部反汇编实测）：
;     Alt1 0x080415A0  pool 0x08041760   cmp r5,r8
;     Alt2 0x08042408  pool 0x08042620   bl StringLength → r8 = len-6（按字节数）
;     Main 0x08042B14  pool 0x08042C38   movs r1,#7 → r8 = 7（固定 7）
;   ⇒ 只有 Alt2 会随中文变长而越界；Main 恒 7 次会截断；三个都要处理。
;
; 【修法（2026-11-24 实施，两个 hook）】
;   hook A  0x08042440  StringCopy(dst=gDSB+3, src=nickname)
;           → 换成「species 查中文名表写完整名」，绕开 nickname[10] 截断。
;   hook B  0x08042536  → 跳过 0x08042536..0x080425A6 整段 0x2B 覆盖，
;           直接到 0x080425A8（第二段 EWRAM→VRAM 拷贝，那一段是需要的）。
;   逻辑见 src/battle/MonName_HealthboxCopy_entry.s。
; =============================================================================

; hook A：0x08042440 → 0x081B5060（距 1.45MB，bl 可达）
.org 0x08042440
    bl MonName_HealthboxCopy_Tramp

.org 0x081B5060
MonName_HealthboxCopy_Tramp:
    ldr r3, =(MonName_HealthboxCopy_Hook | 1)
    bx  r3
.pool

; hook B：0x08042536 → 0x081B5070（距 1.45MB）
;   ★ 覆盖 0x08042536..0x08042538（movs r5,#3 / movs r7,#0 / cmp r7,r8 之前）
;   只覆盖 4 字节，保留 0x0804253A 起的 cmp/bcs（虽然被跳过，但保持字节完整性）
.org 0x08042536
    bl MonName_HealthboxCopy_SkipTiler_Tramp

.org 0x081B5070
MonName_HealthboxCopy_SkipTiler_Tramp:
    ldr r3, =(MonName_HealthboxCopy_SkipTiler_Hook | 1)
    bx  r3
.pool

; hook C：0x080425CC  第二段循环次数 r8 改为「ceil(字数 x 9 / 8)」
;
; 原版 r8 = StringLength(buf+3) - 6。对日文 6 字节名 = 0，对中文就崩了：
;   长翅鸥 = fc0202 + 3x(f7 00 hi lo) + fc010b + b5 + ff = 20B
;   r8 = 20-6 = 14  =>  14 x 64B = 896B  写进只有 384B 的名字区
;   => 越界覆盖 HP 条/框体装饰（实机：上方出现整块白斑）
;
; 正确值：每字 9px，单元 = 8px 宽，所以
;   1字=2  2字=3  3字=4  4字=5  5字=6  6字=7
; 即 r8 = ceil(字数 x 9 / 8)，且硬上限 6（名字区 0x180 = 6 单元）。
; 名字区最多放 5 个汉字（5x9=45px -> ceil(45/8)=6）。
;
; 每轮仍按原版 64B 步进（r5=0..r8-1），渲染侧 p0/p1 的咬合逻辑负责
; 让相邻字共享边界单元（见 PrintNextChar_hook.c 的 grid_emit buffered 分支）。
.org 0x080425CC
    bl MonName_HealthboxCopy_CopyCells_Tramp

.org 0x081B5080
MonName_HealthboxCopy_CopyCells_Tramp:
    ldr r3, =(MonName_HealthboxCopy_CopyCells_Hook | 1)
    bx  r3
.pool

; =============================================================================
; hook D：0x0804264A  敌方路径（备用）的 r8 定型 —— BUG-12 真根因
; -----------------------------------------------------------------------------
; 0x080425B8  bl GetBattlerSide / cmp r0,#0 / bne 0x0804262C
;   ⇒ 敌方 side=1 永远走备用路径 0x0804262C，其循环入口是 0x0804264A。
;   hook C 只补了主路径 0x080425CC（我方专用），备用路径的 r8 一直是
;   原版 StringLength(gDSB)-6 = 14（中文 3 字 20B），导致：
;     ① 14x64B=896B 写进 384B 名字区 ⇒ 越界读出血条框绿色渐变（绿色涂块）；
;     ② 备用路径 up=+1..+14 / dn=+9..+22 区间重叠 ⇒ 后半程 up 覆盖前半程 dn
;        ⇒ 汉字下半截全丢（破碎残字）。
; 修法：备用路径同样接管 r8 = ceil(字数*9/8)，硬限 6。
;   0x0804264A: 00 25 45 45 = movs r5,#0 ; cmp r5,r8（覆盖 4B，返回后重放）
;   返回地址 0x0804264E = bge.n ⇒ 跳 0x0804264F（bx 清 bit0 落回 0x0804264E）
; =============================================================================
.org 0x0804264A
    bl MonName_HealthboxCopy_CopyCellsAlt_Tramp

.org 0x081B5088
MonName_HealthboxCopy_CopyCellsAlt_Tramp:
    ldr r3, =(MonName_HealthboxCopy_CopyCellsAlt_Hook | 1)
    bx  r3
.pool

; =============================================================================
; [P12] 遭遇文本「野生的XXX」：用 species 查新表写完整名
; -----------------------------------------------------------------------------
; 0x0811C7AA = bl GetMonData(mon, 2, sp)，是 FD 03（物种名占位符）的展开点。
; 源 nickname[10] 装不下 3 汉字 → 第 3 字只有半个，后面是越界残渣。
; 本 hook 换成「species → 新表 0x1EB0AF4」，完整名自带 FF，
; 后续 0x0811C7B0 的 StringCopyN 遇 FF 即停，不会截断。
;
; 0x0811C7AA → 0x08800000 距 7.2MB，超 bl 的 ±4MB，两级跳：
;   bl 到 0x081B504C（距 0.6MB）→ ldr/bx 到 game.bin
; 0x081B504C 在原版 355B 连续 0x00 空洞内，未被任何 .org 占用。
; =============================================================================

.org 0x0811C776
    bl NickSlot_Tramp

; ★★ 2026-11-27：\0C 分支的第二条取名字路径（画面实际用的是这条）★★
;
; 静态：\0C 分支 = 0x0811C20C，体内有**两处** GetMonData：
;   0x0811C776  bl（已 hook 为 NickSlot_Tramp）—— 带 party 索引计算
;   0x0811C7AA  bl 0x08039F24  mon,2,sp       —— ★ 本 hook
;
; 动态（GDB 0x0811C7AE 断点，看 LR 区分）实测：
;   LR=0x0803A564 -> sp 是中文（f7 00 05 7d 火焰鸡）  ← 走 0x0811C776 那条
;   LR=0x08039FBA -> sp 是日文（96 5c 84 ae 73 バシャーモ）← 走 0x0811C7AA 这条
;   后者 r2=0x03004298（gPlayerParty+8 昵称）/ r3=0x0202362C（显示缓冲）
;   ⇒ 出招句「バシャーモ使出了抓」用的就是这条，必须单独 hook。
;
; 进入本 hook 时（0x0811C7AA 处）：r0=mon, r1=2, r2=sp(dst)
; 与 NickSlot_Hook 契约完全一致，直接复用。
.org 0x0811C7AA
    bl NickSlot2_Tramp

; ★★ 2026-11-28：解除 StringGetEnd10 的 13 字节硬上限（4 字名被截断）★★
;
; 症状（bot 实测 20261128T044532_942656 帧 091）：
;   对话框显示「野生的负电拍↑倒下了！」
;   第 4 个「拍」只剩一个孤立 F7 字节，画成一个残字（用户说的 ↑）。
;
; 静态证据：
;   StringGetEnd10 @0x08004290
;     0x8004292  adds r3, r0      ; r3 = buf
;     0x8004294  movs r4, #0xd    ; ★ r4 = 13，硬编码上限
;     0x8004298  ... 逐字节找 FF，找到就返回
;     0x80042AA  cmp  r2, r4
;     0x80042AC  blo  0x8004298   ; 未到 13 继续
;     0x80042AE  adds r0, r3, r2
;     0x80042B0  movs r1, #0xff
;     0x80042B2  strb r1, [r0]    ; ★ 到 13 就强塞 FF 截断
;
;   调用点 0x0811C7B0  bl 0x08004290 —— 就在 \0C 分支刚取完名字之后。
;
; 为什么 13 字节不够：
;   日文名按 1 字节/字设计（「マイナン」=4B + FF = 5B）；
;   中文名是 4 字节/字（F7 00 hi lo）：
;     3 字 = 12B + FF = 13B   ← 刚好卡线（火焰鸡能显示）
;     4 字 = 16B + FF = 17B   ← ★ 超限，截到 3 字，「负电拍拍」只剩「负电拍」
;     5 字 = 20B + FF = 21B   ← 更严重
;
; 实测显示缓冲（帧 091）：
;   f7 00 04 24 | f7 00 03 2e | f7 00 0a 21 | f7
;   负            电            拍            ← 孤立 f7（第 4 字被腰斩）
;
; 修法：中文名在名表里**自带 FF 终止符**，不需要按长度截断；
;   把这个调用换成「遇 FF 即停、无上限」的原地截断即可。
;
; 注意：StringCopy @0x08004308 是 (dst, src) 两参数版，签名不符；
;   这里自己写一个原地版 StrEndUnlim(buf)：扫到 FF 就返回，不做任何长度截断。
.org 0x0811C7B0
    bl StrEndUnlim_Tramp

.org 0x081B50E4
StrEndUnlim_Tramp:
    ldr r3, =(StrEndUnlim | 1)
    bx  r3
.pool

; ★★ 2026-11-28（第二轮）：血条名字这处 StringGetEnd10 也必须解除截断 ★★
;
; ═══ 2026-11-30 ★已回退★：这处改动是「对手变蛋/坏蛋」的根因 ═══
;
; 静态（0x08042410 sub_80451A0 取名字段）：
;   0x804242A  adds r0, r5      ; r0 = mon
;   0x804242C  movs r1, #2      ; MON_DATA_NICKNAME
;   0x804242E  mov  r2, sp      ; ★ dst = 局部 nickname[10]，只有 10 字节！
;   0x8042430  bl   0x08039F24  ; GetMonData(mon, 2, sp)
;   0x8042436  bl   0x08004290  ; StringGetEnd10(sp) —— 13 字节硬截断
;   0x8042440  bl   0x081B5060  ; NickCopy_Tramp（我们的 hook）
;
; 把 0x8042436 换成 StrEndUnlim（不截断）是**严重错误**：
;   GetMonData 会往**只有 10 字节的栈缓冲 sp** 写完整中文名（最多 20B），
;   溢出部分直接覆盖紧跟其后的局部变量，最终写进 gBattleMons：
;
; GDB 实测（run 20261130T213159，断点 0x0803A036 校验失败分支）：
;   mon=0x030044F0 （换人后的对手）
;     +08 = f7 00 0b bd f7 00 0d 8c f7 00   ← 中文名 12B 写进 nickname[10]
;     +12 = 01  (language)
;     +13 = 07  ← ★ isBadEgg|hasSpecies|isEgg 全被置位
;     +20 = f7 00 00 00 ...                 ← 加密数据区被 "f7 00" 前缀污染
;
; 后果（用户实机复现）：
;   ① 贴图变成蛋（isEgg=bit2 置位）
;   ② 血量框名字走「蛋」分支 → 显示「坏蛋」
;   ③ 加密区被污染 → checksum（0x080384E8 算 +0x20..0x50）失配
;      → 0x0803A028 校验失败分支把 +13 置 0x07，标记固化，永久存留
;
; ★ 结论：nickname[10] 是 Gen3 定长字段，中文 4B/字塞不下。
;   这条路径**必须保留原版截断**，长名字正确做法是走 species 查表
;   （MonName_HealthboxCopy_Hook 在 0x08042440 已经这么做了），不能放开写入长度。
;
; 原样恢复 StringGetEnd10 调用：
.org 0x08042436
    bl 0x08004290

; =============================================================================
; ★★ 2026-11-30：「坏手」真根因 —— 蛋分支硬编码只拷 5 字节 ★★
; -----------------------------------------------------------------------------
; （上面 0x08042436 那条不是「坏手」的原因，真因在 GetMonData 内部，见下。）
;
; ── 症状（用户实机复刻，2026-11-28）──────────────────────────────────
;   随便遇敌（蛇纹熊 Lv12）→ 换人 → 对手名字从「蛇纹熊」变成「坏手♀」，
;   且此后一直存留（不是瞬时帧）。
;
; ── 定位过程（动态优先，GDB 实测 run 20261130T181555）──────────────
;   断点 0x08042440（血条取名字），dump r5 指向的 gBattleMons 结构：
;
;     mon=0x030044F0  (蛇纹熊 species 263)
;       +08  f7 00 0b bd f7 00 0d 8c f7 00   <- nickname[10]
;       +12  01   (language)
;       +13  07   ★ isBadEgg bit0 = 1 ！！！
;     +14  75 53 57 ff ...
;
;     同场另外两只（正常）：
;     mon=0x03004290  +12 01  +13 02  -> bit0 = 0
;     mon=0x030042F4  +12 01  +13 02  -> bit0 = 0
;
;   ⇒ 这只怪在存档里本来就被标记为「坏蛋」（+13 bit0=1），
;     于是 GetMonData(MON_DATA_NICKNAME) 走**蛋分支**而不是常规 nickname 分支。
;
; ── 蛋分支（0x0803A1AC，GetMonData 内 field=2 的 handler）──────────
;   0x803A1AC  mov  r0, sb
;   0x803A1AE  ldrb r1, [r0, #0x13]   ; r1 = mon+0x13
;   0x803A1B0  movs r0, #1
;   0x803A1B2  ands r0, r1            ; 取 bit0
;   0x803A1B4  cmp  r0, #0
;   0x803A1B6  beq  0x803A1D0         ; bit0==0 -> 常规 nickname 分支
;   ↓ 蛋分支
;   0x803A1B8  movs r4, #0
;   0x803A1BA  ldr  r2, [pc, #0x10]   ; r2 = 蛋串指针
;   0x803A1BC  adds r0, r7, r4        ; dst = out + i
;   0x803A1BE  adds r1, r4, r2
;   0x803A1C0  ldrb r1, [r1]
;   0x803A1C2  strb r1, [r0]
;   0x803A1C4  adds r4, #1
;   0x803A1C6  cmp  r4, #4            ; ★★ 硬编码：只拷 5 字节
;   0x803A1C8  bls  0x803A1BC
;   0x803A1CA  b    0x803A212         ; -> dst[i] = FF 收尾
;
; ── 为什么 5 字节在原版够、在我们的版本不够 ─────────────────────────
;   原版蛋串 = 0x083DCACC `ダメタマゴ`
;     91 72 60 6f 8b | ff          = 5 个假名(5B) + FF
;     ⇒ 拷 5 字节刚好装完，FF 由 0x803A212 补上，完全正确。
;
;   我们这版把 0x083DCACC 译成「坏蛋」并被 redirect 到 0x0956E4B0：
;     f7 00 05 42 | f7 00 02 ee | ff   = 2 个汉字(8B) + FF
;     ⇒ 只拷前 5 字节 = `f7 00 05 42 f7`
;        ——「坏」完整，第二字只剩一个悬空的 F7 前缀，后面接内存残留。
;     ⇒ 渲染出来就是「坏手」（「手」来自残留或后续字节错位解读）。
;
;   ★ 这是**本轮引入的回归**：译文从 5 字节日文变成 8 字节中文，
;     撞上了原版为日文量身定制的 5 字节硬上限。
;
; ── 修法 ───────────────────────────────────────────────────────────
;   把「拷满 5 字节」改成「遇 FF 即停」，与 StrEndUnlim 同一思路。
;   0x803A1C6 的 `cmp r4,#4 / bls` 只有 4 字节，放不下新逻辑，
;   所以从 0x803A1C6 起跳到蛋串拷贝的独立实现（EggNameCopy）。
;   进入时：r2 = 蛋串指针，r7 = 输出缓冲，r4 = 当前下标（已拷 1 字节）。
;   新逻辑：继续逐字节拷，遇 FF 停；随后落到 0x803A212 由原版补 FF 收尾。
;
;   安全性：蛋串来自 0x0956E4B0（redirect 后的新副本），自带 FF 终止符；
;   输出缓冲由调用方按 gDisplayedStringBattle 大小准备，最坏 8 字节，
;   小于该缓冲余量。
; ★★ 2026-12-01 实验：暂时停用本 hook，验证它是否为「+0x43 被写 0x40 → checksum
;    失配 0x4000 → 坏蛋」的写入者。停用后 0x0803A1C6 保持原版
;    `cmp r4,#4 ; bls 0x803a1bc`，蛋名字回到 5 字节截断（坏蛋名会再显示成「坏手」）。
;    这是**为定位根因而做的对照**，确认后立刻按正确方案重做。
; .org 0x0803A1C6
;     bl EggNameCopy_Tramp
;
; .org 0x081B50F0
; EggNameCopy_Tramp:
;     ldr r3, =(EggNameCopy | 1)
;     bx  r3
; .pool

.org 0x081B504C
NickSlot_Tramp:
    ldr r3, =(NickSlot_Hook | 1)
    bx  r3
.pool

.org 0x081B50D8
NickSlot2_Tramp:
    ldr r3, =(NickSlot_Hook | 1)
    bx  r3
.pool

; =============================================================================
; [P41] 战斗对话框 `\0C` / `\0F` 名字：用 species 查新表写完整中文名
; -----------------------------------------------------------------------------
; ── 定位过程（2026-11-27，动态实测，非推演）─────────────────────────────
; 在 GetMonData(0x08039F24) 设断点跑 battle_kill，统计 mode==2(NICKNAME) 的
; 调用者 LR，共 21 次，分布：
;   0x0806B370  12 次  （背包/其他）
;   0x08042434   3 次  （血条框，已有 MonName_HealthboxCopy hook）
;   0x0811C7AE   2 次  （遭遇文本，已有 NickSlot hook）
;   0x0811C9E6   2 次  ← ★ 本 hook 目标：战斗对话框 \0C/\0F
;   0x0802BCAE / 0x08030CCA  各 1
;
; ── 反汇编 0x0811C9C8 起（实测）────────────────────────────────────────
;   0x811C9D4  ldrb r1,[r4,#2]      ; r4 = 战斗槽项，[r4+2] = 槽号
;   0x811C9D8  r0 = slot * 100
;   0x811C9DA  ldr  r1,=0x03004290 ; 队伍基址
;   0x811C9DC  r0 = &gBattleMons[slot]
;   0x811C9DE  movs r1, #2          ; MON_DATA_NICKNAME
;   0x811C9E0  mov  r2, sp          ; dst
;   0x811C9E2  bl   0x08039F24      ; ★ GetMonData(mon,2,dst) ← 本 hook
;   0x811C9E6  b    0x811CA28
;
; 进入本 hook 时寄存器：r0=mon, r1=2, r2=dst —— 与 NickSlot(0x0811C7AA)
; 完全一致，故直接复用 NickSlot_Hook（species → 0x09EB0AF4 + species*24）。
;
; ── 为什么必须换数据源 ────────────────────────────────────────────────
; nickname[10] 是 Gen3 存档定长字段，存的是**日文原名**（本项目铁律：
; 存档绝不改成中文，否则串回日版乱码）。所以对话框读到的是
; `バシャーモ`，而血条框因为走了 MonName_HealthboxCopy 才显示「火焰鸡」。
; 本 hook 与 NickSlot / MonName_HealthboxCopy 同一套做法：读 species 查中文名表，
; 存档一个字节都不碰。
;
; ── 跳转方式 ──────────────────────────────────────────────────────────
; 0x0811C9E2 -> 0x08800000 距 6.9MB，超 bl 的 ±4MB ⇒ 两级跳。
; 中继放在 0x081B5090（原版该处 112B 全 0 空洞；
; 避开 0x081B5060/5070/5080/5088/504C 与 party 的 0x081B5100）。
; =============================================================================

.org 0x0811C9E2
    bl NickDlg_Tramp

.org 0x081B5090
NickDlg_Tramp:
    ldr r3, =(NickSlot_Hook | 1)
    bx  r3
.pool

; =============================================================================
; [P42] 通用「复制昵称」函数 0x0806B364：species 查新表写完整中文名
; -----------------------------------------------------------------------------
; 目标函数（实测反汇编）：
;   0x0806B364  push {r4,lr}
;   0x0806B366  adds r4, r1, #0     ; r4 = dst（第 2 参数）
;   0x0806B368  movs r1, #2         ; MON_DATA_NICKNAME
;   0x0806B36A  adds r2, r4, #0
;   0x0806B36C  bl   0x08039F24     ; GetMonData(mon,2,dst)
;   0x0806B370  adds r0, r4, #0
;   0x0806B372  bl   0x08004290
;   0x0806B376  pop  {r4} / pop {r1} / bx r1
;
; 全 ROM 实测 33 处调用者，其中 0x0811D164 / 0x0811D3B2 属于
; BattleStringExpandPlaceholders 一族 —— 战斗对话框 `\0F`(B_TXT_BUFF3) 等
; 占位符取名字走这里（帧 047 实测仍是 `バシャーモ要怎么做？` 即此路径）。
;
; 为什么单独写 hook 而不复用 NickSlot：本函数进入时 r1=dst、r2 尚未设置，
; 而 NickSlot 读 r2 当 dst。
;
; 0x0806B364 -> 0x08800000 距 7.58MB，超 bl ±4MB ⇒ 两级跳。
; 中继放 0x081B5098（原版该处起 104B 全 0 空洞，且是 2 字节对齐的偶数地址；
; 已占用：0x081B504C/5060/5070/5080/5088/5090、party 的 0x081B5100..5104）。
; ★ 不能放奇数地址 —— armips 会报 "Branch target must be halfword aligned"。
; ★ 2026-11-27：本 hook 修正了「没保护 r9 导致整机卡死」的 bug。
;   卡死根因（对照 NickSlot_Hook 后确认）：GetMonData 是 C 函数、走编译器
;   序言，r9 属于 callee-saved；我们直接 bx 进它、绕过了正常调用边界，
;   若 hook 自己不保存/恢复 r9，调用者（战斗主循环）的 r9 被改写 ⇒ 跑飞。
;   修法：入口 mov r6, r9、出口 mov r9, r6（与 NickSlot_Hook 完全一致）。
;
; 挂载点（三处，都是 B_BUFF_MON_NICK 取昵称的去路）：
;   0x0806B364  原函数入口：GetMonData(mon,2,dst) + StringGetEnd10(dst)
;               —— `\00の こうげき！` 这类「名字の + 招式」的消息走这里，
;                  是「バシャーモ」没被翻成「火焰鸡」的真正来源。
;   0x0811D164 / 0x0811D3B2  BattleStringExpandPlaceholders 一族的具体取名字点
; =============================================================================

; ★★ 2026-11-27 三次尝试后的定论（卡死根因已确认，非猜测）★★
;
; 前两次都挂在**函数入口** 0x0806B364，两次都整机卡死
; （battle_kill step=52 等 0x04000000 超时 900 帧，f=8206）。
;
; 根因（反汇编逐条核对）：
;   0x0806B364  push {r4, lr}
;   0x0806B366  adds r4, r1, #0
;   0x0806B368  movs r1, #2
;   0x0806B36A  adds r2, r4, #0
;   0x0806B36C  bl   0x08039F24
;   0x0806B370  adds r0, r4, #0
;   0x0806B372  bl   0x08004290     ← StringGetEnd10(dst)
;   0x0806B376  pop  {r4} / pop {r1} / bx r1
;
;   在入口放 bl，lr = 0x0806B368（函数体内），而入口的 push {r4,lr} 被
;   bl 覆盖掉 ⇒ 栈上少了 8 字节。hook 里 bx lr 回到函数体内继续跑，
;   走到尾部 pop {r4}/pop {r1} 时从「从未 push 过的栈」取值，r4/r1 都是
;   垃圾 ⇒ 跑飞卡死。加 r9 保护也救不了（试过，仍卡死）。
;
; ⇒ 正确挂载点：只替换中间那条 `bl GetMonData`（0x0806B36C）。
;   栈完全由原函数 push/pop 管理；hook 返回后 0x0806B370 会自己
;   `adds r0,r4` 并调 StringGetEnd10(dst) 收尾，不会二次出错。
; =============================================================================

; ★ 2026-12-05 BUG-30：本处 bl 替换已停用。
;   0x0806B364 的调用者里，队伍菜单用的是 **小栈缓冲**（原函数靠
;   StringGetEnd10 保证只写 ≤10B+FF）；NickBattleMsg_Hook 会写最多 24B，
;   越界覆盖调用者栈 ⇒ 队伍菜单黑屏（pc=0x04）。实测：只恢复本处仍崩，
;   恢复入口+本处才通过。战斗消息名字已由 NickBuf7（0x0811CA82/CA9A）
;   等**具体调用点**钩子覆盖，此处不再需要。
; .org 0x0806B36C
;     bl NickBattleMsg_Tramp

; ★★ 2026-11-27 找到「抓攻击」名字的真正来源（静态+动态双证）★★
;
; 静态：BattleStringExpandPlaceholders 是**跳转表**分发（0x0811C8F6:
;   lsls r0,r1,#2 / mov pc,r0），表基址 0x0811C904，按消息类型 index：
;     type 7 = B_BUFF_MON_NICK（battle_message.h:74 `#define B_BUFF_MON_NICK 7`）
;   type 7 分支 = 0x0811CA66，体内有两条 GetMonData(mon,2,dst)：
;     0x0811CA82  bank==0（我方，gPlayerParty）
;     0x0811CA9A  bank!=0（敌方，gEnemyParty）
;   两者 dst 都是 r6。
;
; 动态：RAM 快照 080.ram.bin 的 gDisplayedStringBattle(0x0202362C) 实测为
;   96 5c 84 ae 73 | f7 00 03 0b | fe | f7 00 10 d4 | 00 | 攻 | 击 | 3c | ff
;   = バシャーモ + 的 + \n + 抓 + 空格 + 攻击!
;   ⇒ 名字是日文，确实由 type 7 的 GetMonData(NICKNAME) 填入。
;
; 之前挂 0x0806B36C 修好了「巨沼怪获得了…」，那是 type 4 分支走的另一条路；
; 「抓攻击」走 type 7，必须单独挂这两处。
.org 0x0811CA82
    bl NickBuf7_Tramp
.org 0x0811CA9A
    bl NickBuf7_Tramp

.org 0x0811D164
    bl NickCopy_Tramp

.org 0x0811D3B2
    bl NickCopy_Tramp2

.org 0x081B5098
NickBattleMsg_Tramp:
    ldr r3, =(NickBattleMsg_Hook | 1)
    bx  r3
.pool

.org 0x081B50C8
NickBuf7_Tramp:
    ldr r3, =(NickBuf7_Hook | 1)
    bx  r3
.pool

.org 0x081B50A8
NickCopy_Tramp:
    ldr r3, =(NickCopy_Hook | 1)
    bx  r3
.pool

.org 0x081B50B8
NickCopy_Tramp2:
    ldr r3, =(NickCopy_Hook | 1)
    bx  r3
.pool


; =====================================================================
; [已停用 2026-12-05 BUG-30] GetMonNickname 入口改写（0x0806B364）
;
;   原函数契约：GetMonData(NICKNAME,dst) + StringGetEnd10(dst)
;   ⇒ dst 是**调用者缓冲**，原版保证只写 ≤10B+FF。队伍菜单的调用者
;   给小栈缓冲；本入口改写会用 GetMonNickname_Hook 写最多 48B，
;   越界覆盖调用者栈 ⇒ 队伍菜单黑屏（GDB pc=0x04、lr=gPlayerParty+8）。
;
;   实测：只恢复 0x0806B36C 仍崩；连本处一起恢复才通过。
;   GetMonNickname_Hook 函数保留给 NickSlot_Hook 等**已知大缓冲**调用者。
; =====================================================================
; .org 0x0806B364
;     .dh 0x4B00
;     .dh 0x4718
;     .dh (GetMonNickname_Hook | 1) & 0xFFFF
;     .dh ((GetMonNickname_Hook | 1) >> 16) & 0xFFFF
