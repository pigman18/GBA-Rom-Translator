; =============================================================================
; [S01] 摘要信息页「种族名」打印改中文（纯值改写，无分支，不碰结构体）
; 函数 0x0809D230（JP summary_screen，符号表指向的 0x08098 区是错的）：
;   GetMonData(mon,11)=species
;   0x0809D23E lsls #1 ; adds ; 0x0809D242 lsls #1   -> species*6
;   0x0809D244 ldr base(0x081CA354) ; adds            -> 0x081CA354+species*6
;   0x0809D250 bl 0x80F40E0(...,left=4,top=14)         -> 打印「バシャーモ」
; 改：stride 6->24 (lsls #1->#3)，基址字面量 -> CN 表 0x089CA354。
; 该函数随后的 gender 由既有 NameLayoutTiles hook 用 GetStringWidth(name) 定位，
; name 变中文后会自动按中文宽度摆 ♂/♀。
; =============================================================================
.org 0x0809D242
    .dh 0x00E4          ; lsls r4,r4,#3  (原 #1；species*3*8=species*24)
.org 0x0809D274
    .word 0x089CA354    ; gSpeciesNames 基址字面量 -> 中文表
