; =============================================================================
; [S09] BUG-35：队伍动作菜单的大地图技能名未汉化
; -----------------------------------------------------------------------------
; 现象（用户截图 2026-12-06）：队伍界面 → 选中宝可梦 →「要做什么？」动作菜单，
; 第一项野外技能仍显示日文「あまいかおり」「いわくだき」；切换时还会残留旧字。
;
; 来源（静态字节实证）：
;   0x0837B374..0x0837B3DC 是一张 14 项野外技能表，每项 8B：
;     +0 u32 名称指针（指向旧招式名表 0x081CACFC + move*8）
;     +4 u32 使用函数指针（0x0808778D 等）
;   这些名称指针直指旧 8B 招式名条目，绕过管线对 gMoveNames 的 43 处 stride 重写；
;   旧表仍保留日文（如 0x081CB42C=あまいかおり、0x081CB4C4=いわくだき）。
;
; 修法：只改 14 个名称指针，指向已汉化的 stride-32 招式名表：
;   新表 = 0x09EB0AF4 + move*32（与全 ROM 43 处 gMoveNames 引用同一张表）。
;   函数指针/表结构/原版流程一律不动。
; =============================================================================
.org 0x0837B374
    .word 0x09EB0CD4    ; move 15  Cut
.org 0x0837B37C
    .word 0x09EB1D74    ; move 148 Fly
.org 0x0837B384
    .word 0x09EB2A14    ; move 249 Rock Smash
.org 0x0837B38C
    .word 0x09EB13B4    ; move 70  Strength
.org 0x0837B394
    .word 0x09EB1214    ; move 57  Surf
.org 0x0837B39C
    .word 0x09EB0D54    ; move 19  Flash
.org 0x0837B3A4
    .word 0x09EB2F54    ; move 291 Dive
.org 0x0837B3AC
    .word 0x09EB1AD4    ; move 127 Waterfall
.org 0x0837B3B4
    .word 0x09EB1774    ; move 100 Teleport
.org 0x0837B3BC
    .word 0x09EB1654    ; move 91  Dig
.org 0x0837B3C4
    .word 0x09EB2F34    ; move 290 Secret Power
.org 0x0837B3CC
    .word 0x09EB24F4    ; move 208 Milk Drink
.org 0x0837B3D4
    .word 0x09EB1BD4    ; move 135 Soft-Boiled
.org 0x0837B3DC
    .word 0x09EB27B4    ; move 230 Sweet Scent
