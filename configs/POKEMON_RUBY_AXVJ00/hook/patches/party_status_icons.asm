; ============================================================================
; party_status_icons.asm — 队伍菜单状态图标 tileset 迁址（2026-12-10）
;
; 根因：队伍菜单把 7 帧状态图标加载到 BG 字模 0x06006A40（tile 0x152），
;   而队伍列表的中文名/状态文字窗口（模板 0x081BB43C，TPL_TILE_DATA=0x06004000）
;   从 tile 0x14E 起排字；中文 10px 字模每字 2 tile，写到 tile 0x159+，
;   正好覆盖状态图标 tileset（0x152..0x18B），导致睡眠/冰冻图标被字模改写。
;   GDB 实测：translated 写 0x06006B20/0x6B60/0x6BA0（tile 0x159/0x15B/0x15D），
;   origin 同帧 7 帧图标完好（VRAM 与 ROM 逐字节相同）。
;
; 修法：把状态图标 tileset 移到源码本来使用的 0x06007180（tile 0x18C），
;   同时把 PartyMenuPutStatusTilemap 的 tile 基址 0x152 改成 0x18C。
;   两处都是游戏侧常量，文字区与图标区不再共用 tile。
; ============================================================================

; 加载目标：LZDecompressVram(gStatusGfx_Icons, 0x06006A40) -> 0x06007180
.org 0x0806A9FC
.word 0x06007180

; PartyMenuPutStatusTilemap：tile = 0x152 + 4*status -> 0x18C + 4*status
.org 0x0806B3B0
mov r0, 0xC6
