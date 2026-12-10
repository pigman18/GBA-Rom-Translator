-- ============================================================================
-- battle_yawn.lua — 固定对手「呆呆兽 Lv50」，4 个招式全写死「哈欠」
--
-- 【目的】验收招式使用消息译文（2026-12-10）
--   用户报告：对方使出哈欠时描述不对，实际显示成「XX使出了哈欠做了」。
--   静态定位（translate.build.json + ROM 字节实测）：
--     模板 0x083DBECA '\0C\00\n\01' → '\0C使出了\01'
--     后缀表 5 条短串（を つかった！/した！/を した！/ こうげき！/！）
--     YAWN(281) 属 gUnknown_084016BC 的 counter=2 组 ⇒ 后缀「を した！」
--     ⇒ 旧译文「做了!」⇒ 画面「XX使出了哈欠做了!」
--   本场景用于**改后逐帧验收**：应显示「野生的呆呆兽使出了哈欠！」。
--
-- 【固定手段（既有已验证路径）】
--   1) 物种/等级：api.pokecart 写 Route118(0:33) land 遇敌表
--      0x08378A44 的 12 槽（12 槽同物种 ⇒ ChooseWildMonIndex_Land 落哪档
--      都一样，随机性被消灭；docs/POKEMON_RUBY_AXVJ00/60-固定遇敌方案.md）。
--   2) 招式：写敌方 gBattleMons 的 moves/pp（0x020247E0+0x58，moves=+0x0C、
--      pp=+0x24），必须在对手选招之前写（开场台词后、主菜单前），
--      主菜单出现后再补写一次兜底（battle_sweet_scent 同法）。
--
-- 【存档】bot/scenes/POKEMON_RUBY_AXVJ00/saves/probe_bug44_user.sav（Route118 68,7 草丛）
--   为什么不用 Route118_68-7.sav：那份存档队长（火焰鸡 Lv36）status1=0x40 麻痹，
--   哈欠对已有异常状态的目标直接失败（battle_script_commands.c:8931-8941），
--   画面走「しかし うまく きまらなかった！」，抓不到「使出了哈欠」。
--   probe_bug44_user.sav 队长 梦歌仙人掌 Lv20，status1=0x00，同坐标 68:7。
--   副作用（已实测）：该存档队长 box 昵称是乱码字节（いＹふへそま），
--   战斗名字条会显示成「いＹ」——与本场景验收目标无关，两侧一致。
--
-- 用法：
--   python bot/run.py POKEMON_RUBY_AXVJ00 battle_yawn \
--     --save    bot/scenes/POKEMON_RUBY_AXVJ00/saves/probe_bug44_user.sav \
--     --origin  roms/origin/POKEMON_RUBY_AXVJ00.gba \
--     --translated roms/outputs/POKEMON_RUBY_AXVJ00_translated.gba
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

local WILD       = 0x08378A44          -- Route118 land 12 槽 × 4B（两侧字节相同）
local SPECIES    = 79                  -- 呆呆兽（Slowpoke，Lv1 就会哈欠）
local LEVEL      = 50                  -- 高等级保证多回合存活
local PLAYER_BM  = 0x020247E0          -- gBattleMons 实测地址
local ENEMY_BM   = PLAYER_BM + 0x58
local ENEMY_MOVES = ENEMY_BM + 0x0C
local ENEMY_PP    = ENEMY_BM + 0x24
local MOVE_YAWN   = 281                -- 0x0119

local word = (SPECIES << 16) | ((LEVEL & 0xFF) << 8) | (LEVEL & 0xFF)

L.preamble(api)
api.shot("yw_ov")

-- ── 固定遇敌：12 槽全部 呆呆兽 Lv50 ────────────────────────────────────────
api.pokecart{
    { addr = WILD + 0x00, width = 4, value = word, note = "slot0 sp=79 lv50" },
    { addr = WILD + 0x04, width = 4, value = word, note = "slot1 sp=79 lv50" },
    { addr = WILD + 0x08, width = 4, value = word, note = "slot2 sp=79 lv50" },
    { addr = WILD + 0x0C, width = 4, value = word, note = "slot3 sp=79 lv50" },
    { addr = WILD + 0x10, width = 4, value = word, note = "slot4 sp=79 lv50" },
    { addr = WILD + 0x14, width = 4, value = word, note = "slot5 sp=79 lv50" },
    { addr = WILD + 0x18, width = 4, value = word, note = "slot6 sp=79 lv50" },
    { addr = WILD + 0x1C, width = 4, value = word, note = "slot7 sp=79 lv50" },
    { addr = WILD + 0x20, width = 4, value = word, note = "slot8 sp=79 lv50" },
    { addr = WILD + 0x24, width = 4, value = word, note = "slot9 sp=79 lv50" },
    { addr = WILD + 0x28, width = 4, value = word, note = "slot10 sp=79 lv50" },
    { addr = WILD + 0x2C, width = 4, value = word, note = "slot11 sp=79 lv50" },
}

-- ── 在 Route118 草丛遇敌（存档坐标 68,7）──────────────────────────────────
api.hunt{ dir = "DOWN", x = 68, y = 7, steps = 40, timeout = 120 }
api.await{ any_of = { 0x0000, 0xBF40 }, timeout = 1500, tag = "battle" }
api.burst("yw_transition", 20, 8)

-- ── 开场台词推到主菜单 ─────────────────────────────────────────────────────
api.tap("A", 4, 40)
api.burst("yw_intro1", 10, 8)

-- ★ 对手选招之前写死招式（BattlePokemon 已初始化，主菜单还没出现）
api.probe{ addr = ENEMY_BM, len = 0x30, tag = "enemy_intro" }
api.poke{
    { addr = ENEMY_MOVES + 0, width = 4, value = 0x01190119, note = "moves 0/1 = Yawn" },
    { addr = ENEMY_MOVES + 4, width = 4, value = 0x01190119, note = "moves 2/3 = Yawn" },
    { addr = ENEMY_PP,        width = 4, value = 0x1E1E1E1E, note = "PP = 30" },
}
api.probe{ addr = ENEMY_BM, len = 0x30, tag = "enemy_intro_after_poke" }

for i = 2, 3 do
    api.tap("A", 4, 40)
    api.burst(string.format("yw_intro%d", i), 10, 8)
end

api.tap("B", 4, 40)
api.shot("yw_menu")

-- ── 主菜单出现后再写一次兜底 ──────────────────────────────────────────────
api.poke{
    { addr = ENEMY_MOVES + 0, width = 4, value = 0x01190119, note = "moves 0/1 = Yawn" },
    { addr = ENEMY_MOVES + 4, width = 4, value = 0x01190119, note = "moves 2/3 = Yawn" },
    { addr = ENEMY_PP,        width = 4, value = 0x1E1E1E1E, note = "PP = 30" },
}
api.probe{ addr = ENEMY_BM, len = 0x58, tag = "enemy_battlemon" }
api.shot("yw_menu_after_poke")

-- ── 我方选第 1 招（抓），让对手有机会出哈欠 ───────────────────────────────
api.tap("A", 4, 60)
api.burst("yw_moves", 12, 8)
api.shot("yw_move_list")
api.tap("A", 4, 60)

-- ★ 整回合逐帧：我方出招 → 对手「哈欠」消息（本次验收目标）→ 效果消息
api.burst("yw_turn", 160, 1)
api.shot("yw_turn_settled")

-- 回合结束回主菜单
api.tap("A", 4, 60)
api.burst("yw_after_msg", 60, 2)
api.shot("yw_after_msg_settled")

api.tap("B", 4, 40)
api.shot("yw_menu2")

-- ── 第二回合：再让对手放一次哈欠（睡意生效前）────────────────────────────
api.tap("A", 4, 60)
api.tap("A", 4, 60)
api.burst("yw_turn2", 160, 1)
api.shot("yw_turn2_settled")

return api.S
