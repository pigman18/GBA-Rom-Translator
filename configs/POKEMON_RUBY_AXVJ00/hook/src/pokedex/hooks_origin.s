; =============================================================================
; src/pokedex/hooks_origin.s — 图鉴复杂钩子 ROM 订址桩（armips 专用）
; 逻辑侧: UnusedPrintMonName_* / UnusedPrintDecimalNum_*
; IDs: P07 / P26
; =============================================================================

; --- [P07] 图鉴条目屏分类名行：拼接分类+宝可梦短语流一次打印 ---
; pokeruby: src/pokedex.c 条目页分类名行打印（美版静态函数，AXVJ 自命名）
.org UnusedPrintMonName
    ldr r3, =(UnusedPrintMonName_Hook | 1)
    bx r3
.pool

; --- [P26] 图鉴身高/体重：清占位后右对齐打印数字+单位 ---
; pokeruby: UnusedPrintDecimalNum @ US 0x080913A4 → JP 0x0808DDD4
.org UnusedPrintDecimalNum
    ldr r3, =(UnusedPrintDecimalNum_Hook | 1)
    bx r3
.pool

; --- [P27] 图鉴列表页名字列改中文：整函数重实现 CreateMonName @0x0808AD44 ---
;   原 buf 12B/上限10B 放不下中文，改为 40B + 按同一索引读 CN 表 0x089CA354。
.org 0x0808AD44
    ldr r3, =(CreateMonName_Hook | 1)
    bx r3
.pool

; --- [P28] 图鉴条目页/其它名字打印(同 CreateMonName 结构 @0x0808DCBC) 改中文 ---
.org 0x0808DCBC
    ldr r3, =(CreateMonName_Hook | 1)
    bx r3
.pool
