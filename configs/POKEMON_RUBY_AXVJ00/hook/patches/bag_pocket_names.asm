; =============================================================================
; [口袋名] 背包口袋名文本 + 字号注入（BG 固定文字，不是 sprite）
; -----------------------------------------------------------------------------
; 绘制入口由 src/bag/PocketName_hook.c 接管：
;   静态 0x0809FEB0 / 滑动 0x0809FEF0 → 运行时用 normal 字库画到 BG2 tile 区，
;   不再读原表 0x08397A94 的日文预渲染 tile。
;
; 本 patch 只提供 hook 读取的数据：
;   0x087FFF40: 5 × u32 名字指针（行 1..5）
;   0x087FFF54: 参数 u8 pitch, ink_top, ink_h, tile_base, 4B 保留
;   0x087FFF5C 起: 每个名字的 F7 token（最多 6 字）
;
; charmap 码位：
;   道 0x0307 / 具 0x078F / 精 0x075B / 灵 0x08BC / 球 0x0B14
;   招 0x1043 / 式 0x0C02 / 学 0x0E90 / 习 0x0DD4 / 器 0x0AB2
;   树 0x0C3C / 果 0x04C3 / 重 0x10A9 / 要 0x0EF1 / 物 0x0DB5 / 品 0x0A72
; =============================================================================
.org PocketName_LabelPtrs
PocketNameLabelTable:
    .word PocketNameText_Dougu
    .word PocketNameText_Ball
    .word PocketNameText_TM
    .word PocketNameText_Berry
    .word PocketNameText_Key

.org PocketName_Params
    ; pitch, ink_top, ink_h, tile_base
    ; NORMAL 字库实测墨迹 y2..13（12 行），ink_top 必须 2；
    ; 取 3 会丢掉最上一行，视觉上字顶被裁。
    .byte 12, 2, 12, 0x80
    .byte 0, 0, 0, 0

PocketNameText_Dougu:              ; 道具
    .byte 0xF7, 0x00, 0x03, 0x07
    .byte 0xF7, 0x00, 0x07, 0x8F
    .byte 0xFF

PocketNameText_Ball:               ; 精灵球
    .byte 0xF7, 0x00, 0x07, 0x5B
    .byte 0xF7, 0x00, 0x08, 0xBC
    .byte 0xF7, 0x00, 0x0B, 0x14
    .byte 0xFF

PocketNameText_TM:                 ; 招式学习器
    .byte 0xF7, 0x00, 0x10, 0x43
    .byte 0xF7, 0x00, 0x0C, 0x02
    .byte 0xF7, 0x00, 0x0E, 0x90
    .byte 0xF7, 0x00, 0x0D, 0xD4
    .byte 0xF7, 0x00, 0x0A, 0xB2
    .byte 0xFF

PocketNameText_Berry:              ; 树果
    .byte 0xF7, 0x00, 0x0C, 0x3C
    .byte 0xF7, 0x00, 0x04, 0xC3
    .byte 0xFF

PocketNameText_Key:                ; 重要物品
    .byte 0xF7, 0x00, 0x10, 0xA9
    .byte 0xF7, 0x00, 0x0E, 0xF1
    .byte 0xF7, 0x00, 0x0D, 0xB5
    .byte 0xF7, 0x00, 0x0A, 0x72
    .byte 0xFF
