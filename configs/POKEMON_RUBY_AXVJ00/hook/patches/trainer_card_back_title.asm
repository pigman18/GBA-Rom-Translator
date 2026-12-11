; 训练家卡片背面标题后缀「のトレーナーカード」→「的训练家卡片」
;
; 背景（2026-12-12 实测）：
;   0x08090B10  TrainerCard_Back_PrintName：
;     sub sp,#0xC; StringCopyN(sp, suffix, 0xA); Menu_PrintText(sp, 19, 2);
;     Menu_PrintText(playerName, 19 - width, 2)
;   后缀 literal 在 0x08090B50，原值 0x08389D6C（9 字 + FF = 10B）。
;   流水线把该词条标记为已翻译但没有改写这个 literal（实测产物仍是
;   0x08389D6C），且 0xA 的拷贝上限会把中文 F7 token 截断（实测只剩
;   空白/缺字）。
;
; 做法：把栈缓冲 0xC→0x20、拷贝上限 0xA→0x19（25B），后缀放在
;   0x08810000（6 个 F7 token + FF = 25B），literal 指过去。
;   gStringVar1 不参与；该函数只用 sp 缓冲。
.org 0x08810000
TrainerCardBackTitleCn:
    .byte 0xF7,0x00,0x03,0x0B   ; 的
    .byte 0xF7,0x00,0x0E,0x9E   ; 训
    .byte 0xF7,0x00,0x08,0x8A   ; 练
    .byte 0xF7,0x00,0x05,0xBD   ; 家
    .byte 0xF7,0x00,0x07,0xB6   ; 卡
    .byte 0xF7,0x00,0x0A,0x67   ; 片
    .byte 0xFF
.align 4

.org 0x08090B12
    .hword 0xB088               ; sub sp, #0x20
.org 0x08090B18
    .hword 0x2219               ; movs r2, #0x19
.org 0x08090B46
    .hword 0xB008               ; add sp, #0x20
.org 0x08090B50
    .word TrainerCardBackTitleCn
