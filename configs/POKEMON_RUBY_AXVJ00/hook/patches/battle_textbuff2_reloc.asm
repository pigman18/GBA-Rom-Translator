; =============================================================================
; [S08] BUG-34：gBattleTextBuff2 扩容/移位，避免 16B 战斗文本缓冲溢出写坏 gBattle_BG0_Y
; -----------------------------------------------------------------------------
; 根因（静态源码 + 动态逐帧双证，2026-12-06）：
;   gBattleTextBuff2 = TEXT_BUFF_ARRAY_COUNT = 16B（tools/pokeruby/include/battle_message.h:4）。
;   中文「香甜气息」4 字 × 4B = 16B 正好占满；BufferStringBattle 的 case 4 先
;   StringCopy(gBattleTextBuff2, gMoveNames[...])，再 ChooseTypeOfMoveUsedString 追加「！」
;   (3C FF) —— 写到 0x030041F0 = gBattle_BG0_Y，得到 0xFF3C。
;   BG0 纵向滚动被写坏：菜单少滚 4px（红框顶边 112→116）；滚到未初始化 map 行
;   （空 tile 0/1）即呈现黑/白块。
;   证据：GDB watch PC=0x08004300 r3=0x030041F1 r1=0x0958EE09；
;         burst 逐帧：黑帧 ss_bd_01..07 的 0x030041F0=0xFF3C，正常帧 ss_bd_09+=0x0000，
;         且两态 BG0 map/字模/调色板/IO 完全相同。
;
; 修法：把 gBattleTextBuff2 从 0x030041E0 迁到 EWRAM 空区 0x0203A000（0x40B 可用：
;   14 帧全零、origin/translated ROM 均 0 处字面量引用）。该缓冲只在 BufferStringBattle
;   内构建并即时被 BattleStringExpandPlaceholders 展开，不与堆/grid diag(0x0203E000)/
;   Bag scratch(0x02038258) 重叠。全 ROM 23 处 0x030041E0 字面量全部重指。
;   不碰全局 StringCopy / 不改编码协议 / 不改原版流程。
;
; origin 23 处地址：
;   08009FB0 0800A080 08011D24 08017204 08017AC8 08017DB4 0801D81C 0801DBAC
;   080207EC 080210AC 08021F6C 08023404 08023470 08025A74 080276A4 0803C6E4
;   0803DF84 0810DDBC 0810E8EC 0811BAA8 0811BD18 0811BD40 0811BFB0
; =============================================================================
.org 0x08009FB0
    .word 0x0203A000
.org 0x0800A080
    .word 0x0203A000
.org 0x08011D24
    .word 0x0203A000
.org 0x08017204
    .word 0x0203A000
.org 0x08017AC8
    .word 0x0203A000
.org 0x08017DB4
    .word 0x0203A000
.org 0x0801D81C
    .word 0x0203A000
.org 0x0801DBAC
    .word 0x0203A000
.org 0x080207EC
    .word 0x0203A000
.org 0x080210AC
    .word 0x0203A000
.org 0x08021F6C
    .word 0x0203A000
.org 0x08023404
    .word 0x0203A000
.org 0x08023470
    .word 0x0203A000
.org 0x08025A74
    .word 0x0203A000
.org 0x080276A4
    .word 0x0203A000
.org 0x0803C6E4
    .word 0x0203A000
.org 0x0803DF84
    .word 0x0203A000
.org 0x0810DDBC
    .word 0x0203A000
.org 0x0810E8EC
    .word 0x0203A000
.org 0x0811BAA8
    .word 0x0203A000
.org 0x0811BD18
    .word 0x0203A000
.org 0x0811BD40
    .word 0x0203A000
.org 0x0811BFB0
    .word 0x0203A000
