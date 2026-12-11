@echo off
REM build.bat - compile src/ -> out/game.bin (VMA 0x08800000)
REM Naming: src/{domain}/{Method}_hook.c + entry.s + hooks_origin.s (armips side)
REM Requires arm-none-eabi-gcc in PATH.

set PREFIX=arm-none-eabi-
set CC=%PREFIX%gcc
set OBJCOPY=%PREFIX%objcopy

set SRC_ROOT=src
set MAP_POPUP=%SRC_ROOT%\map_name_popup
set BATTLE=%SRC_ROOT%\battle
set POKEDEX=%SRC_ROOT%\pokedex
set SUMMARY=%SRC_ROOT%\summary
set OPTION=%SRC_ROOT%\option
set POKENAV=%SRC_ROOT%\pokenav
set PARTY=%SRC_ROOT%\party
set OUT=out
set BUILD=%OUT%\obj
set LINK_DIR=link

set CFLAGS=-mthumb -mcpu=arm7tdmi -ffreestanding -O2 -fno-builtin -Wall -Iinclude -I%SRC_ROOT% -nostdlib -c %EXTRA_CFLAGS%
set ASFLAGS=-mthumb -mcpu=arm7tdmi -ffreestanding -x assembler-with-cpp -c
set LDFLAGS=-mthumb -mcpu=arm7tdmi -nostdlib -T %LINK_DIR%/game.ld -Wl,-Map=%OUT%/game.map

if not exist %BUILD% mkdir %BUILD%

echo === Assembling entry.s ===
%CC% %ASFLAGS% %SRC_ROOT%\text\entry.s -o %BUILD%\text_entry.o
if errorlevel 1 exit /b 1

echo === Compiling PrintNextChar_hook.c (JP takeover engine) ===
%CC% %CFLAGS% %SRC_ROOT%\text\PrintNextChar_hook.c -o %BUILD%\PrintNextChar_hook.o
if errorlevel 1 exit /b 1

echo === Compiling text\text_tile.c (tile placement + conflict avoidance) ===
%CC% %CFLAGS% %SRC_ROOT%\text\text_tile.c -o %BUILD%\text_tile.o
if errorlevel 1 exit /b 1

echo === Compiling text\text_control.c (FC/FA-FF control state machine) ===
%CC% %CFLAGS% %SRC_ROOT%\text\text_control.c -o %BUILD%\text_control.o
if errorlevel 1 exit /b 1

echo === Compiling text\text_draw.c (4bpp compose + tile placement + draw entry) ===
%CC% %CFLAGS% %SRC_ROOT%\text\text_draw.c -o %BUILD%\text_draw.o
if errorlevel 1 exit /b 1

echo === Compiling text\TextSource_hook.c (preset name pointer remap) ===
%CC% %CFLAGS% %SRC_ROOT%\text\TextSource_hook.c -o %BUILD%\TextSource_hook.o
if errorlevel 1 exit /b 1

echo === Assembling text\TextSource_entry.s ===
%CC% %ASFLAGS% %SRC_ROOT%\text\TextSource_entry.s -o %BUILD%\TextSource_entry.o
if errorlevel 1 exit /b 1

echo === Compiling common\MonName.c (unified species-name display) ===
%CC% %CFLAGS% %SRC_ROOT%\common\MonName.c -o %BUILD%\MonName.o
if errorlevel 1 exit /b 1

echo === Compiling common\TrainerName.c (unified preset-name display) ===
%CC% %CFLAGS% %SRC_ROOT%\common\TrainerName.c -o %BUILD%\TrainerName.o
if errorlevel 1 exit /b 1

rem 2026-11-11: paging scheme (page table / PHYS pool / column pool) retired entirely.
rem Runtime logic all lives in PrintNextChar_hook.c + include/text_grid.h:
rem tile id is a pure function of screen row/col; font bank 0x09000000 is loaded by font_patch,
rem no page table at build time; engine.run_full() no longer patches 0x09500000 afterwards.
rem reference/ removed 2026-11-02: 5 ref* symbols had no callers (was ~8KB).

echo === Assembling map_name_popup\entry.s ===
%CC% %ASFLAGS% %MAP_POPUP%\entry.s -o %BUILD%\MapNamePopup_entry.o

echo === Compiling map_name_popup\MapNamePopup_hook.c ===
%CC% %CFLAGS% %MAP_POPUP%\MapNamePopup_hook.c -o %BUILD%\MapNamePopup_hook.o
if errorlevel 1 exit /b 1

echo === Assembling battle\NickSlot_entry.s (P12 遭遇文本) ===
%CC% %ASFLAGS% %BATTLE%\NickSlot_entry.s -o %BUILD%\NickSlot_entry.o
echo === Assembling battle\MonName_HealthboxCopy_entry.s (BUG-12 血条名字) ===
%CC% %ASFLAGS% %BATTLE%\MonName_HealthboxCopy_entry.s -o %BUILD%\MonName_HealthboxCopy_entry.o
echo === Assembling battle\NickCopy_entry.s (P42 通用复制昵称) ===
%CC% %ASFLAGS% %BATTLE%\NickCopy_entry.s -o %BUILD%\NickCopy_entry.o
echo === Assembling battle\NickBattleMsg_entry.s (P43 战斗消息取昵称) ===
%CC% %ASFLAGS% %BATTLE%\NickBattleMsg_entry.s -o %BUILD%\NickBattleMsg_entry.o
echo === Assembling battle\NickBuf7_entry.s (P44 B_BUFF_MON_NICK) ===
%CC% %ASFLAGS% %BATTLE%\NickBuf7_entry.s -o %BUILD%\NickBuf7_entry.o
if errorlevel 1 exit /b 1

echo === Assembling battle\StrEndUnlim_entry.s (4+ 字名截断修复) ===
%CC% %ASFLAGS% %BATTLE%\StrEndUnlim_entry.s -o %BUILD%\StrEndUnlim_entry.o
if errorlevel 1 exit /b 1

echo === Assembling battle\EggNameCopy_entry.s (蛋名 5 字节上限修复) ===
%CC% %ASFLAGS% %BATTLE%\EggNameCopy_entry.s -o %BUILD%\EggNameCopy_entry.o
if errorlevel 1 exit /b 1

echo === Compiling party\PartyMenuDoPrintMonNickname (BUG-13) ===
%CC% %CFLAGS% %PARTY%\PartyMenuDoPrintMonNickname_hook.c -o %BUILD%\PartyMenuDoPrintMonNickname_hook.o
if errorlevel 1 exit /b 1
%CC% %ASFLAGS% %PARTY%\PartyMenuDoPrintMonNickname_entry.s -o %BUILD%\PartyMenuDoPrintMonNickname_entry.o
if errorlevel 1 exit /b 1
echo === Compiling party\DrawMonDescriptorStatus (BUG-36/37) ===
%CC% %CFLAGS% -O0 %PARTY%\DrawMonDescriptorStatus_hook.c -o %BUILD%\DrawMonDescriptorStatus_hook.o
if errorlevel 1 exit /b 1
%CC% %ASFLAGS% %PARTY%\DrawMonDescriptorStatus_entry.s -o %BUILD%\DrawMonDescriptorStatus_entry.o
if errorlevel 1 exit /b 1

echo === Compiling bag\PocketName (BG pocket names) ===
rem -O1：复杂嵌套循环在 -O2 下曾被证伪（同 SummaryMemo/PokeNav 先例）
%CC% %CFLAGS% -O1 %SRC_ROOT%\bag\PocketName_hook.c -o %BUILD%\PocketName_hook.o
if errorlevel 1 exit /b 1
%CC% %ASFLAGS% %SRC_ROOT%\bag\PocketName_entry.s -o %BUILD%\PocketName_entry.o
if errorlevel 1 exit /b 1


if errorlevel 1 exit /b 1

rem [P03] 2026-11-24 撤销：UpdateNickInHealthbox_hook.c / _entry.s 不再编译
rem （CpuSet 池补丁已全部恢复原版 0x04000008，配套 C 只导出常量，无调用者）

echo === Assembling pokedex\UnusedPrintMonName_entry.s ===
%CC% %ASFLAGS% %POKEDEX%\UnusedPrintMonName_entry.s -o %BUILD%\UnusedPrintMonName_entry.o
if errorlevel 1 exit /b 1

echo === Compiling pokedex\UnusedPrintMonName_hook.c ===
%CC% %CFLAGS% %POKEDEX%\UnusedPrintMonName_hook.c -o %BUILD%\UnusedPrintMonName_hook.o
if errorlevel 1 exit /b 1

echo === Assembling pokedex\UnusedPrintDecimalNum_entry.s ===
%CC% %ASFLAGS% %POKEDEX%\UnusedPrintDecimalNum_entry.s -o %BUILD%\UnusedPrintDecimalNum_entry.o
if errorlevel 1 exit /b 1

echo === Compiling pokedex\UnusedPrintDecimalNum_hook.c ===
%CC% %CFLAGS% %POKEDEX%\UnusedPrintDecimalNum_hook.c -o %BUILD%\UnusedPrintDecimalNum_hook.o
if errorlevel 1 exit /b 1

echo === Compiling pokedex\PokedexName_hook.c (list name to CN) ===
%CC% %CFLAGS% %POKEDEX%\PokedexName_hook.c -o %BUILD%\PokedexName_hook.o
if errorlevel 1 exit /b 1

echo === Assembling summary\SummaryScreen_PrintTrainerMemo_entry.s ===
%CC% %ASFLAGS% %SUMMARY%\SummaryScreen_PrintTrainerMemo_entry.s -o %BUILD%\SummaryScreen_PrintTrainerMemo_entry.o
if errorlevel 1 exit /b 1

echo === Compiling summary\SummaryScreen_PrintTrainerMemo_hook.c ===
@rem -O1: -O2 miscompiles the PCS copy loop into a no-exit loop (used to hang on summary page)
%CC% %CFLAGS% -O1 %SUMMARY%\SummaryScreen_PrintTrainerMemo_hook.c -o %BUILD%\SummaryScreen_PrintTrainerMemo_hook.o
if errorlevel 1 exit /b 1

echo === Assembling summary\SummaryScreen_PrintNicknameGender_entry.s ===
%CC% %ASFLAGS% %SUMMARY%\SummaryScreen_PrintNicknameGender_entry.s -o %BUILD%\SummaryScreen_PrintNicknameGender_entry.o
if errorlevel 1 exit /b 1

echo === Compiling summary\SummaryScreen_PrintNicknameGender_hook.c ===
%CC% %CFLAGS% %SUMMARY%\SummaryScreen_PrintNicknameGender_hook.c -o %BUILD%\SummaryScreen_PrintNicknameGender_hook.o
if errorlevel 1 exit /b 1

echo === Assembling option\DrawOptionMenuChoice_entry.s ===
%CC% %ASFLAGS% %OPTION%\DrawOptionMenuChoice_entry.s -o %BUILD%\DrawOptionMenuChoice_entry.o
if errorlevel 1 exit /b 1

echo === Compiling option\DrawOptionMenuChoice_hook.c ===
%CC% %CFLAGS% %OPTION%\DrawOptionMenuChoice_hook.c -o %BUILD%\DrawOptionMenuChoice_hook.o
if errorlevel 1 exit /b 1

echo === Assembling pokenav\PokeNav_PrintMenuTip_entry.s ===
%CC% %ASFLAGS% %POKENAV%\PokeNav_PrintMenuTip_entry.s -o %BUILD%\PokeNav_PrintMenuTip_entry.o
if errorlevel 1 exit /b 1

echo === Compiling pokenav\PokeNav_PrintMenuTip_hook.c ===
%CC% %CFLAGS% %POKENAV%\PokeNav_PrintMenuTip_hook.c -o %BUILD%\PokeNav_PrintMenuTip_hook.o
if errorlevel 1 exit /b 1

echo === Assembling pokenav\PokeNav_TrainerEye_FormatListLine_entry.s ===
%CC% %ASFLAGS% %POKENAV%\PokeNav_TrainerEye_FormatListLine_entry.s -o %BUILD%\PokeNav_TrainerEye_FormatListLine_entry.o
if errorlevel 1 exit /b 1

echo === Compiling pokenav\PokeNav_TrainerEye_FormatListLine_hook.c ===
%CC% %CFLAGS% -O1 %POKENAV%\PokeNav_TrainerEye_FormatListLine_hook.c -o %BUILD%\PokeNav_TrainerEye_FormatListLine_hook.o
if errorlevel 1 exit /b 1

echo === Assembling pokenav\PokeNav_TrainerEye_DetailEnter_entry.s ===
%CC% %ASFLAGS% %POKENAV%\PokeNav_TrainerEye_DetailEnter_entry.s -o %BUILD%\PokeNav_TrainerEye_DetailEnter_entry.o
if errorlevel 1 exit /b 1

echo === Compiling pokenav\PokeNav_TrainerEye_DetailEnter_hook.c ===
%CC% %CFLAGS% %POKENAV%\PokeNav_TrainerEye_DetailEnter_hook.c -o %BUILD%\PokeNav_TrainerEye_DetailEnter_hook.o
if errorlevel 1 exit /b 1

echo === Assembling pokenav\PokeNav_TrainerEye_PrintTitle_entry.s ===
%CC% %ASFLAGS% %POKENAV%\PokeNav_TrainerEye_PrintTitle_entry.s -o %BUILD%\PokeNav_TrainerEye_PrintTitle_entry.o
if errorlevel 1 exit /b 1

echo === Compiling pokenav\PokeNav_TrainerEye_PrintTitle_hook.c ===
%CC% %CFLAGS% %POKENAV%\PokeNav_TrainerEye_PrintTitle_hook.c -o %BUILD%\PokeNav_TrainerEye_PrintTitle_hook.o
if errorlevel 1 exit /b 1

echo === Assembling pokenav\PokeNav_TrainerEye_TitleBlit_entry.s ===
%CC% %ASFLAGS% %POKENAV%\PokeNav_TrainerEye_TitleBlit_entry.s -o %BUILD%\PokeNav_TrainerEye_TitleBlit_entry.o
if errorlevel 1 exit /b 1

echo === Compiling pokenav\PokeNav_TrainerEye_TitleBlit_hook.c ===
%CC% %CFLAGS% %POKENAV%\PokeNav_TrainerEye_TitleBlit_hook.c -o %BUILD%\PokeNav_TrainerEye_TitleBlit_hook.o
if errorlevel 1 exit /b 1

echo === Assembling pokenav\PokeNav_TrainerEye_PrintTitleSprite_entry.s ===
%CC% %ASFLAGS% %POKENAV%\PokeNav_TrainerEye_PrintTitleSprite_entry.s -o %BUILD%\PokeNav_TrainerEye_PrintTitleSprite_entry.o
if errorlevel 1 exit /b 1

echo === Assembling pokenav\PokeNav_TrainerEye_SkipListRow_entry.s ===
%CC% %ASFLAGS% %POKENAV%\PokeNav_TrainerEye_SkipListRow_entry.s -o %BUILD%\PokeNav_TrainerEye_SkipListRow_entry.o
if errorlevel 1 exit /b 1

echo === Compiling pokenav\PokeNav_TrainerEye_SkipListRow_hook.c ===
%CC% %CFLAGS% %POKENAV%\PokeNav_TrainerEye_SkipListRow_hook.c -o %BUILD%\PokeNav_TrainerEye_SkipListRow_hook.o
if errorlevel 1 exit /b 1

echo === Assembling pokenav\PokeNav_TrainerEye_ListRedraw_entry.s ===
%CC% %ASFLAGS% %POKENAV%\PokeNav_TrainerEye_ListRedraw_entry.s -o %BUILD%\PokeNav_TrainerEye_ListRedraw_entry.o
if errorlevel 1 exit /b 1

echo === Compiling pokenav\PokeNav_TrainerEye_ListRedraw_hook.c ===
%CC% %CFLAGS% %POKENAV%\PokeNav_TrainerEye_ListRedraw_hook.c -o %BUILD%\PokeNav_TrainerEye_ListRedraw_hook.o
if errorlevel 1 exit /b 1

echo === Compiling pokenav\PokeNav_SearchName_hook.c (search list/detail names) ===
%CC% %CFLAGS% %POKENAV%\PokeNav_SearchName_hook.c -o %BUILD%\PokeNav_SearchName_hook.o
if errorlevel 1 exit /b 1

echo === Assembling pokenav\PokeNav_SearchName_entry.s ===
%CC% %ASFLAGS% %POKENAV%\PokeNav_SearchName_entry.s -o %BUILD%\PokeNav_SearchName_entry.o
if errorlevel 1 exit /b 1

echo === Assembling pokenav\PokeNav_SearchDetailLine_entry.s ===
%CC% %ASFLAGS% %POKENAV%\PokeNav_SearchDetailLine_entry.s -o %BUILD%\PokeNav_SearchDetailLine_entry.o
if errorlevel 1 exit /b 1

echo === Assembling pokenav\PokeNav_SearchDetailName_entry.s ===
%CC% %ASFLAGS% %POKENAV%\PokeNav_SearchDetailName_entry.s -o %BUILD%\PokeNav_SearchDetailName_entry.o
if errorlevel 1 exit /b 1

echo === Compiling pokenav\PokeNav_SearchListRowText_hook.c ===
%CC% %CFLAGS% %POKENAV%\PokeNav_SearchListRowText_hook.c -o %BUILD%\PokeNav_SearchListRowText_hook.o
if errorlevel 1 exit /b 1

echo === Assembling pokenav\PokeNav_SearchListRowText_entry.s ===
%CC% %ASFLAGS% %POKENAV%\PokeNav_SearchListRowText_entry.s -o %BUILD%\PokeNav_SearchListRowText_entry.o
if errorlevel 1 exit /b 1

echo === Assembling box\BoxPanel_Name_entry.s ===
%CC% %ASFLAGS% %SRC_ROOT%\box\BoxPanel_Name_entry.s -o %BUILD%\BoxPanel_Name_entry.o
if errorlevel 1 exit /b 1

echo === Compiling box\BoxPanel_Name_hook.c (PC box panel name) ===
%CC% %CFLAGS% %SRC_ROOT%\box\BoxPanel_Name_hook.c -o %BUILD%\BoxPanel_Name_hook.o
if errorlevel 1 exit /b 1

echo === Linking game.elf ===
@rem text_entry.o must be FIRST: main.asm JP2CHS_Entry = GameBinAddresses = bin start.
@rem bag: P38 left=0x10, P39 cmp#7 (hooks_origin.s); list clipping in PrintNextChar.
%CC% %LDFLAGS% -o %OUT%/game.elf ^
  %BUILD%/text_entry.o ^
  %BUILD%/PrintNextChar_hook.o ^
  %BUILD%/text_tile.o ^
  %BUILD%/text_control.o ^
  %BUILD%/text_draw.o ^
  %BUILD%/TextSource_entry.o %BUILD%/TextSource_hook.o ^
  %BUILD%/MonName.o ^
  %BUILD%/TrainerName.o ^
  %BUILD%/MapNamePopup_entry.o ^
  %BUILD%/MapNamePopup_hook.o ^
  %BUILD%/NickSlot_entry.o %BUILD%/MonName_HealthboxCopy_entry.o %BUILD%/NickCopy_entry.o %BUILD%/NickBattleMsg_entry.o %BUILD%/NickBuf7_entry.o %BUILD%/StrEndUnlim_entry.o %BUILD%/EggNameCopy_entry.o ^
  %BUILD%/PartyMenuDoPrintMonNickname_hook.o %BUILD%/PartyMenuDoPrintMonNickname_entry.o ^
  %BUILD%/DrawMonDescriptorStatus_hook.o %BUILD%/DrawMonDescriptorStatus_entry.o ^
  %BUILD%/PocketName_hook.o %BUILD%/PocketName_entry.o ^
  %BUILD%/UnusedPrintMonName_entry.o ^
  %BUILD%/UnusedPrintMonName_hook.o ^
  %BUILD%/UnusedPrintDecimalNum_entry.o ^
  %BUILD%/UnusedPrintDecimalNum_hook.o ^
  %BUILD%/PokedexName_hook.o ^
  %BUILD%/SummaryScreen_PrintTrainerMemo_entry.o ^
  %BUILD%/SummaryScreen_PrintTrainerMemo_hook.o ^
  %BUILD%/SummaryScreen_PrintNicknameGender_entry.o ^
  %BUILD%/SummaryScreen_PrintNicknameGender_hook.o ^
  %BUILD%/DrawOptionMenuChoice_entry.o ^
  %BUILD%/DrawOptionMenuChoice_hook.o ^
  %BUILD%/PokeNav_PrintMenuTip_entry.o ^
  %BUILD%/PokeNav_PrintMenuTip_hook.o ^
  %BUILD%/PokeNav_TrainerEye_FormatListLine_entry.o ^
  %BUILD%/PokeNav_TrainerEye_FormatListLine_hook.o ^
  %BUILD%/PokeNav_TrainerEye_DetailEnter_entry.o ^
  %BUILD%/PokeNav_TrainerEye_DetailEnter_hook.o ^
  %BUILD%/PokeNav_TrainerEye_PrintTitle_entry.o ^
  %BUILD%/PokeNav_TrainerEye_PrintTitle_hook.o ^
  %BUILD%/PokeNav_TrainerEye_TitleBlit_entry.o ^
  %BUILD%/PokeNav_TrainerEye_TitleBlit_hook.o ^
  %BUILD%/PokeNav_TrainerEye_PrintTitleSprite_entry.o ^
  %BUILD%/PokeNav_TrainerEye_SkipListRow_entry.o ^
  %BUILD%/PokeNav_TrainerEye_SkipListRow_hook.o ^
  %BUILD%/PokeNav_TrainerEye_ListRedraw_entry.o ^
  %BUILD%/PokeNav_TrainerEye_ListRedraw_hook.o ^
  %BUILD%/PokeNav_SearchName_hook.o ^
  %BUILD%/PokeNav_SearchName_entry.o ^
  %BUILD%/PokeNav_SearchDetailLine_entry.o ^
  %BUILD%/PokeNav_SearchDetailName_entry.o ^
  %BUILD%/PokeNav_SearchListRowText_hook.o ^
  %BUILD%/PokeNav_SearchListRowText_entry.o ^
  %BUILD%/BoxPanel_Name_entry.o ^
  %BUILD%/BoxPanel_Name_hook.o
if errorlevel 1 exit /b 1

echo === Generating game.bin ===
%OBJCOPY% -O binary %OUT%/game.elf %OUT%/game.bin
if errorlevel 1 exit /b 1

echo === Generating game_syms.asm ===
rem Stream emit: no copy-vars, no silent fallback. Missing symbol -> no line ->
rem armips errors at use site (loud failure beats jumping to 0x08800000).
> %OUT%\game_syms.asm (
    echo ; Auto-generated from out/game.map - do not edit
    for %%S in (CreateMonName_Hook TextTile_Register MonName_HealthboxCopy GetMonNickname_Hook MonName_ForDisplay MonName_ReverseLookupJp PlaceholderString_Hook TextSource_MenuPrintText_Entry MapName_DisplayCellLength UnusedPrintMonName_Hook UnusedPrintDecimalNum_Hook SummaryScreen_PrintTrainerMemo_Hook SummaryScreen_NameLayoutTiles_Hook SummaryPanel_ExtendBg3 SummaryTask_After SummaryPage_After DrawOptionMenuChoice_Hook PokeNav_PrintMenuTip_Hook PokeNav_TrainerEye_FormatListLine_Hook PokeNav_TrainerEye_DetailEnter_Hook PokeNav_TrainerEye_PrintTitle_Hook PokeNav_TrainerEye_PrintTitleSprite_Hook PokeNav_TrainerEye_TitleBlit_Hook PokeNav_TrainerEye_SkipListRow_Hook PokeNav_TrainerEye_ListRedraw_Hook PokeNav_SearchName_Hook PokeNav_SearchDetailLine_Hook PokeNav_SearchDetailName_Hook PokeNav_SearchListRowText_Hook NickSlot_Hook MonName_HealthboxCopy_Hook MonName_HealthboxCopy_SkipTiler_Hook MonName_HealthboxCopy_CopyCells_Hook MonName_HealthboxCopy_CopyCellsAlt_Hook NickCopy_Hook NickBattleMsg_Hook NickBuf7_Hook StrEndUnlim EggNameCopy PartyMenuDoPrint_Hook DrawMonDescriptorStatus_Hook PocketName_StaticHook PocketName_SlideHook PocketName_AfterRedraw_C PartyName_LookupJp PartyName_AdjustX BoxPanel_Name_Entry BoxPanel_Row4_Buf TextTile_InjectEnd PokeNav_SearchListRowText_Inject) do (
        for /f "tokens=1" %%a in ('findstr /R "%%S$" %OUT%\game.map') do @echo %%S equ %%a
    )
)

echo Build OK: %OUT%\game.bin
for %%F in (%OUT%\game.bin) do echo Size: %%~zF bytes
