; =============================================================================
; [顶部导航器] POKéMON NAVIGATOR 条带（BG1）→ 宝可梦 导航器
; -----------------------------------------------------------------------------
; 对照 CN 汉化版：CN 在 0x080EEEB0 处把 tileset/map 指针改为其重定位数据。
; 日版同位置代码：
;   0x080EA0D4 ldr r0,=0x083B4BD0 (tileset) → VRAM 0x0600C000
;   0x080EA0E8 ldr r0,=0x083B5148 (map)     → VRAM 0x0600D800
; 本 patch 把 CN 的两块 LZ77(swap) 数据原样放到 ROM 空闲区，并改这两个指针。
; 调色板实测与日版 BG bank1 逐字节相同，无需改。
; =============================================================================
.org 0x08655200
NavTitleTiles:
    .incbin "./assets/nav_title_tiles.bin"

.org 0x08655A00
NavTitleMap:
    .incbin "./assets/nav_title_map.bin"

.org 0x080EA0E0
    .word NavTitleTiles

.org 0x080EA0F4
    .word NavTitleMap
