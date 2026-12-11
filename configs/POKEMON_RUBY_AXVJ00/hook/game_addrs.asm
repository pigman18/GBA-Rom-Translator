; AXVJ (Pocket Monsters Ruby JP) — master address & constant file
; ROM SHA1: 5C5E546720300B99AE45D2AA35C646C8B8FF5C56
; Single source of truth for hook addresses. Referenced by:
;   - main.asm / src/*.s  (equ, via .include "./game_addrs.asm")
;   - game.h ADDR_*       (via scripts/font/gen_game_h_from_addrs.py, `; C:` markers)
; 2026-08 purged: only equ actually referenced by hook (asm .org/call or
; C game.h ADDR_*). Removed addresses → symbols/pokeruby_jp.sym UNVERIFIED.

; --- Core text printer ---
; PrintNextChar ≈ pret/pokeruby PrintNextChar (src/text.c)；P01 订其入口整函数替换
PrintNextChar                          equ 0x080032F8
CallViaR2                              equ 0x081B12DC  ; C: ADDR_CALL_VIA_R2
FontFuncTable                          equ 0x081BB3AC  ; C: ADDR_FONT_FUNC_TABLE

; --- Glyph draw / blit (C layer via ADDR_* in src/game.h) ---
CopyGlyph1bppTo4bpp                    equ 0x08003830  ; C: ADDR_COPY_GLYPH_1BPP_4BPP
CopyGlyph2bppTo4bpp                    equ 0x080038A0  ; C: ADDR_COPY_GLYPH_2BPP_4BPP
GetGlyphTilePointers                   equ 0x08003730  ; C: ADDR_GET_GLYPH_TILE_PTRS
UpdateTilemap                          equ 0x080036DC  ; C: ADDR_UPDATE_TILEMAP
; 原生 tm1 等宽打印（FontFuncTable[1] @0x081BB3AC[1]）：FontSubTable[fontNum]
; 写预渲染字体 tile 表项 + [win+0x1B](cursorTileX)+=1。PCS 字形分发专用。
PrintGlyph_TextMode1_Origin            equ 0x0800360C  ; C: ADDR_PRINT_GLYPH_TM1_ORIGIN
; 分区器（多帧字库加载 worker，(tpl, startOffset, glyphIdx)——gdb 采集 2656 命中
; 实证 JP 与美版同址；窗体初始化=旧文本作废=CHS 页游标复位点）。
InitWindowTileData                     equ 0x08002A50  ; C: ADDR_INIT_WINDOW_TILE_DATA
; FA/FB → DrawInitialDownArrow：画等 A 的 ▼（再进 state 8/9）
DrawInitialDownArrow                   equ 0x08003F4C  ; C: ADDR_DRAW_INITIAL_DOWN_ARROW
; P05 桩已折入 text.c static DrawInitialDownArrow（2026-08-24，入口不再订址）：
; 相位同步后尾跳原版主体延续点（原跳板 ldr r3,=0x08003DAD 同源；equ 取偶址）。
DrawInitialDownArrow_Body              equ 0x08003DAC  ; C: ADDR_DRAW_INITIAL_DOWN_ARROW_BODY

; --- text_jp2chs.c 全面接管所需的其余原生态（2026-08-23 反汇编定案） ---
Text_ClearWindow                       equ 0x08003BA8  ; C: ADDR_TEXT_CLEAR_WINDOW
PlayBGM                                equ 0x080724AC  ; C: ADDR_PLAY_BGM
PlaySE                                 equ 0x080724CC  ; C: ADDR_PLAY_SE

; --- String util ---
StringLength                           equ 0x0800436C
; GetGlyphWidth/GetStringWidth：AXVJ 无原生函数，勿再订址（2026-08-22 反汇编定论）
; - 0x08004228 实为 {u32,u32} 表查映射（表@0x081BB8D4，6 callers），非宽度；
; - 0x08004530 实为 FA~FF 控制码字符串展开复制（125 callers），非宽度；
; - 日版打印步进由 FontFuncTable 各处理器硬编码（FontFunc[0]@0x08003568 画后 [win+0x18]+=2）；
; - 全 ROM 无 FC 控制码 switch 比较链、无 cmp#0x16 的 GetExtCtrlCodeLength 特征；
; - 美版才有（US=0x080048E8/0x08004BCC，pokeRS 挂 +2/+0x100）；中文宽度由 PrintNextChar_C 自管。

; --- 图鉴分类名行（UnusedPrintMonName，参数 name/left/top）---
UnusedPrintMonName                     equ 0x0808DD60
; 图鉴身高/体重数字（UnusedPrintDecimalNum，参数 value/left/top）
UnusedPrintDecimalNum                  equ 0x0808DDD4
; 能力页训练家备忘整段（AXVJ PokemonSummaryScreen_PrintTrainerMemo）
SummaryScreen_PrintTrainerMemo         equ 0x0809D03C  ; C: ADDR_SUMMARY_PRINT_TRAINER_MEMO
; 能力页物种名旁性别：原 bl StringLength @ 0x0809D256（D274 名表字面量勿动）
SummaryScreen_NameLayoutTiles          equ 0x0809D256
SummaryScreen_NameLayoutTiles_Epilogue equ 0x0809D26E
SummaryScreen_PrintGender              equ 0x0809D278
; 图鉴「???」占位串（AC*5 + 后缀 + FA FF）
DexTextUnknownPoke                     equ 0x083E9688  ; C: ADDR_DEX_TEXT_UNKNOWN_POKE

; --- Menu (shop/bag InitMenu ▶) ---
Menu_PrintText                         equ 0x0806F16C  ; C: ADDR_MENU_PRINT_TEXT
Menu_BlankWindowRect                   equ 0x0806F1D8  ; C: ADDR_MENU_BLANK_WINDOW_RECT
DrawOptionMenuChoice                   equ 0x080889F0  ; 设置窗口选项绘制（dst[2]=style）

; --- 领航员主菜单 tip（JP @0x080EA6C8；美版 sub_80EF428 不同：日版无 Align/CLEAR）---
; 表：kind0=083B8F24 / kind1=083B8F40 / kind2=083B8F4C；Print(str,4,17)
PokeNav_PrintMenuTip                   equ 0x080EA6C8
PokeNav_TipTable0                      equ 0x083B8F24  ; C: ADDR_POKENAV_TIP_TABLE0
PokeNav_TipTable1                      equ 0x083B8F40  ; C: ADDR_POKENAV_TIP_TABLE1
PokeNav_TipTable2                      equ 0x083B8F4C  ; C: ADDR_POKENAV_TIP_TABLE2
; 训练家之眼列表行拼接（space + class pad10 + name）；空槽填 0x11 空格
; 左侧 bg：grid_bg 认 tpl@0x081BB7B4；左栏打印 Init(0x25)（EC2E0/EBA1C）
PokeNav_TrainerEye_FormatListLine      equ 0x080F228C
PokeNav_TrainerEye_DetailEnter         equ 0x080EBF9C  ; 进详情拆说明指针
PokeNav_TrainerEye_PrintTitle          equ 0x080EF558  ; 红条标题 DMA
PokeNav_TrainerEye_PrintTitleSprite    equ 0x080EF43C  ; 红条标题精灵（详情）
PokeNav_TrainerEye_SkipListRow         equ 0x080EC364  ; 进详情时列表行重画（仅一处调用）
PokeNav_TrainerEye_ListRedraw          equ 0x080EBD2C  ; 列表重画；NEED_BLANK 时左栏重印
PokeNav_TrainerEye_DetailCase4Left     equ 0x080F2402  ; case4 里 bl 左栏 EC2E0 → nop
PokeNav_TrainerEye_PrintLocation       equ 0x080EB9C0  ; 左栏地点
PokeNav_TrainerEye_PrintLeftLabels     equ 0x080EBA40  ; 左栏标签 r0=mode
PokeNav_TrainerEye_PrintLeftStats      equ 0x080EC2E0  ; 左栏统计 r0=sel
PokeNav_BlkPtr                         equ 0x083B4BAC  ; C: ADDR_POKENAV_BLK_PTR
StringFill                             equ 0x080046F8  ; C: ADDR_STRING_FILL

; --- 领航员「状态 → 查找」列表/详情名字（2026-12-08）---
; 名字构造 sub_80F6514（pokeruby US 0x080F6514 → JP 0x080EF614）。
; 0x080EF696 原版两条移位：species 取到 r0 后转 r6；hook 重放后接入中文名。
; 0x080EB488 详情第二行 bl Menu_PrintText(unk88E9[index],13,3)。
; 两个跳板复用 0x081B50A0 / 0x081B5054 的 8B 空洞。
PokeNav_SearchName                     equ 0x080EF696
PokeNav_SearchName_Stub                equ 0x081B50A0
PokeNav_SearchDetailLine               equ 0x080EB488
PokeNav_SearchDetailLine_Stub          equ 0x081B5054
; 详情第一行 bl Menu_PrintText(unk882D[index],13,1)；跳板 0x081B50C0 为 8B 全零空洞。
PokeNav_SearchDetailName               equ 0x080EB442
PokeNav_SearchDetailName_Stub          equ 0x081B50C0
; 列表行打印 0x080EBCB4 内、Menu_PrintText 之前（adds r0,r5 / movs r1,#13）
PokeNav_SearchListRowText              equ 0x080EBCEE
PokeNav_SearchListRowText_Stub         equ 0x081B50B0

; --- 背包列表（地址备查；P37/P38 已撤，改 PrintNextChar 网格，见 BAG_LIST_TILE_COLLISION.md）---
Bag_RedrawPocket                      equ 0x080A0BF4  ; 口袋总绘跳转 items/key/TM/berry
Bag_PrintTMName                       equ 0x080A0770  ; TM/浆果名 Print helper（r2=left）

; --- 图鉴列表页名字列（唯一来源，C 里 DEX_NAME_COLUMN 同步此值）---
; 原版 0x17。汉化用 0x16：名字左移一格，给四/五字名（森林蜥蜴 / 代欧奇希斯）
; 多 8px，避免顶破列表右缘。编号末位与名首相邻；抢 tile 由 grid_tile_resolved 防。
DEX_NAME_COLUMN                        equ 0x16

; --- 商店金钱框文字左移（BUG-17）---
; 0x080B3050 原版 `adds r1, r6`（r1 = x = 金额打印的 left 入参）。
; 改成 movs r1,#0xFF(-1)：0x080B2FF8 内部按 (x + 0xC0) & 0xFF 折算，
; 于是 left 从 192 变成 191，只让文字列起点左移 1 格；
; 窗口边框在 0x080B304A 用 r6 原值绘制，完全不受影响。
SHOP_MONEY_TEXT_LEFT                   equ 0xFF

; 窗口边框（0x080B304A）仍用原始 x，完全不受影响。
; 左移后 12px 的「元」落在 c11+c12 白底，不再压 c13 边框（黑带消失）。



; --- Width / map-name popup ---
; 宽度函数定论见上方 String util 节注释（0x4B1C/0x4CC0 亦为 proximity 错猜）。
; 日版 DrawMapNamePopup：StringLength 后仍 GetMapName(fill=10) 填 0x00；
; 钩 StringLength 位点并跳过 pad+二次 GetMapName → MenuPrint。
DrawMapNamePopup                       equ 0x0809F654
DrawMapNamePopup_StringLength          equ 0x0809F67E
; --- 扩展区 / game.bin 装入点 ---
GameBinAddresses                       equ 0x08800000  ; C: ADDR_GAME_BIN
; StyleLeft 表已移除（宝可梦名起笔左移 = hook 常量 CHS_NAME_PHRASE_LEFT）
; PhraseOffsets / PhraseTable 已废弃（2026-11-12）：短语表不再生成，
; 0x08810000 / 0x08820000 两段归还为空闲。不要再用这两个地址。
FontChsNormal                          equ 0x09000000  ; C: ADDR_FONT_CHS_NORMAL
; 8px 小汉库（meowth 管线生成，与 Normal 同 128B/字 容器；队伍名等小字窗使用）
FontChsSmall                           equ 0x09100000  ; C: ADDR_FONT_CHS_SMALL
; 中汉库（9x11 墨迹，2026-11-02 新增第 4 槽；源 middle.bdf）
; 落点 0x09320000 在原版 8MB ROM 之外，且与 Sym/SlotTable/tiles 均不重叠。
FontChsMiddle                          equ 0x09320000  ; C: ADDR_FONT_CHS_MIDDLE
; 0x09500000 段：串页方案（2026-11-11 白天）曾在此后置烙入 4.4MB 页表，
; 该方案因「页池盖住原版场景图块」已整体退役，新引擎是纯函数 tile 网格，
; 构建期零页表。此常量只作历史地址登记，main.asm 不 include、C 不引用。
PageTableVMA                           equ 0x09500000
; FontFunc[1] 二级分发表 / font1/4 配对表（文档参考）
FontSubTable                           equ 0x081BB3BC  ; C: ADDR_FONT_SUBTABLE
FontType1Map                           equ 0x081B34A8  ; C: ADDR_FONT_TYPE1_MAP
; Sym punct: free ROM after Small; Font3 8x16 4bpp U+L (not 16x16 2bpp)
PokeRSFontChsSymAddress                equ 0x091E0000  ; C: ADDR_FONT_CHS_SYM
; 0x09EA0000 归还为空闲。不要在 hook 里重新引入查表。
; EWRAM pitch slots (JP+CN share CHS pool; do not dual-path FontFunc):
;   ChsPitchCtrl  @ 0x0203FF80 (16B): cur, gen, pad[2], age[8]
;   ChineseTileState slots[8] @ 0x0203FF90 (64B)
ChsPitchCtrl                           equ 0x0203FF80  ; C: ADDR_CHS_PITCH_CTRL
ChsPitchSlots                          equ 0x0203FF90  ; C: ADDR_CHS_PITCH_SLOTS
; 遗留单槽（hook 未用，供 docs/config）；2026-08-23 起复用为首字存 EWRAM 变量：
;   mode1 动态 tile 分配游标（text_jp2chs AllocGlyphTiles）——引擎静态变量会落
;   BSS，而 game.bin 无运行时加载器（写 ROM 被忽略/读为垃圾），必须放 EWRAM。
ChineseTileState                       equ 0x0203FFF8  ; C: ADDR_GLYPH_ALLOC_NEXT
; CHS scratch 页游标表（2026-08-25）：{u16 tilemap_lo, u16 cursor} × 8。
; 扫描实证 0x0203FFD2-0x0203FFF7 无游戏字面量引用（FFD0/D1 为调色板覆盖变量）。
GlyphPageCurTab                        equ 0x0203FFD2  ; C: ADDR_GLYPH_PAGE_CURTAB
; DrawOptionMenuChoice 选中调色板覆盖（避开 FFF0/F7F8）
OptPaletteOverride                     equ 0x0203FFD0  ; C: ADDR_OPT_PALETTE_OVERRIDE
OptFgColor                             equ 0x0203FFD1  ; C: ADDR_OPT_FG_COLOR
; AXVJ gMenu @ IWRAM — InitMenu(left, top, n); Redraw prints ▶
GMenu                                  equ 0x03000618  ; C: ADDR_GMENU
; eBattleInterfaceGfxBuffer (AXVJ literal; docs/ref only — 门控 textMode==2)
BattleIfGfx                            equ 0x02020004  ; C: ADDR_BATTLE_IF_GFX

; --- Healthbox ---
; JP nick 遮罩：CpuSet 共享长度池 0x04000008→0x04000006（见 HookInOrigin/UpdateNickInHealthbox.s）
; 勿用美版 0x080451A0 / 错误 Δ 0x08045138（JP 上该址不是本函数）
UpdateNickInHealthbox                  equ 0x08042B14
UpdateNickInHealthbox_Pool             equ 0x08042C38
UpdateNickInHealthbox_Alt1_Pool        equ 0x08041760
UpdateNickInHealthbox_Alt2_Pool        equ 0x08042620

; --- HW / lib ---
CpuSet                                 equ 0x081B1294

; --- BUG-36: TM/HM 学习列表状态描述符（2026-12-06） ---
; DrawMonDescriptorStatus: 日版 0x08068EB8（美版 party_menu.c:1129 同构）
; gDescriptorMapPtrs: 函数字面量 0x0835058C（单打 0..5 / 双打 6..11）
; IsDoubleBattle: 0x0807593C（函数内 bl；符号表标 UNVERIFIED，已反汇编核对）
; Bug36_LabelPtrs: origin 8MB 尾部 0xFF 空洞 0x087FFF00（60B 文本/指针表）
DrawMonDescriptorStatus               equ 0x08068EB8
gDescriptorMapPtrs                    equ 0x0835058C  ; C: ADDR_DESC_MAP_PTRS
IsDoubleBattle                        equ 0x0807593C
Bug36_LabelPtrs                       equ 0x087FFF00  ; C: ADDR_BUG36_LABEL_PTRS
PocketName_LabelPtrs                  equ 0x087FFF80  ; C: ADDR_POCKET_LABEL_PTRS
PocketName_Params                     equ 0x087FFF94  ; C: ADDR_POCKET_PARAMS

; 训练家之眼：详情退回后 ListRedraw 需 Blank 右栏（旧 game.h 手工宏，补入源）
TeListNeedBlank                       equ 0x0203FF8C  ; C: ADDR_TE_LIST_NEED_BLANK
