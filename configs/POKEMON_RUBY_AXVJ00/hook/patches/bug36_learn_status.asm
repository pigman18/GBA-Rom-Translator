; =============================================================================
; [BUG-36] TM/HM 学习队伍列表状态文本（patch 注入的文本/指针）
; -----------------------------------------------------------------------------
; 这部分不是普通文本串：DrawMonDescriptorStatus（日版 0x08068EB8）从预渲染
; 描述符表取 7×2 tile 号直接写 BG0 map。hook（src/party/Bug36_LearnStatus_*）
; 负责主渲染；本 patch 只提供 hook 读取的标签指针与 F7 文本。
;
; 地址 0x087FFF00：origin 8MB 尾部连续 0xFF 空洞（当前产物同区也全 0xFF），
; 不与字体/翻译/扩展区分配冲突。60B：
;   0x00  3 × u32 标签指针
;   0x0C  可学习  4 × F7 00 hi lo
;   0x1C  不可学  4 × F7 00 hi lo
;   0x2C  已学会  4 × F7 00 hi lo
;
; charmap 码位（configs/POKEMON_RUBY_AXVJ00/charmap.txt）：
;   可 0x07D7 / 以 0x0F24 / 学 0x0E90 / 习 0x0DD4
;   不 0x01D6 / 能 0x09D2
;   已 0x0F21 / 经 0x075D / 会 0x056E
; =============================================================================
.org Bug36_LabelPtrs

Bug36_LabelTable:
    .word Bug36_TextAble
    .word Bug36_TextNotAble
    .word Bug36_TextLearned

Bug36_TextAble:                 ; 可以学习 (0x8C)
    .byte 0xF7, 0x00, 0x07, 0xD7
    .byte 0xF7, 0x00, 0x0F, 0x24
    .byte 0xF7, 0x00, 0x0E, 0x90
    .byte 0xF7, 0x00, 0x0D, 0xD4

Bug36_TextNotAble:              ; 不能学习 (0x9A)
    .byte 0xF7, 0x00, 0x01, 0xD6
    .byte 0xF7, 0x00, 0x09, 0xD2
    .byte 0xF7, 0x00, 0x0E, 0x90
    .byte 0xF7, 0x00, 0x0D, 0xD4

Bug36_TextLearned:              ; 已经学会 (0xA8)
    .byte 0xF7, 0x00, 0x0F, 0x21
    .byte 0xF7, 0x00, 0x07, 0x5D
    .byte 0xF7, 0x00, 0x0E, 0x90
    .byte 0xF7, 0x00, 0x05, 0x6E
