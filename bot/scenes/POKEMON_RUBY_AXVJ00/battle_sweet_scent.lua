-- ============================================================================
-- battle_sweet_scent.lua — 固定对手：走路草 Lv50，只会「香甜气息」
--
-- 目的（2026-12-06 用户要求）：
--   1) 固定对方物种 = 走路草（内部 species 43）
--   2) 固定对方等级 = 50（遇敌表 min/max 都写 50）
--   3) 固定对方招式 = 只有香甜气息（move 230），用于复现：
--      ① 对方使用香甜气息后，战斗菜单红色边框下移；
--      ② 我方（Lv4/5 蛇纹熊）逃跑失败时，四格菜单偶发变黑/变白。
--
-- 固定物种/等级的实现：
--   Route110（map 0:25）land 遇敌表 0x083786D0 的 12 个槽全部写成
--   min=max=50、species=43。ChooseWildMonIndex_Land() 无论 RNG 落哪档
--   都取到同一只，随机性被消灭（docs/POKEMON_RUBY_AXVJ00/60-固定遇敌方案.md）。
--   使用 api.pokecart 写 ROM 域，退出即失效，不产生 ROM 副本。
--
-- 固定招式的实现（2026-12-06 静态定位）：
--   struct BattlePokemon（pokeruby include/pokemon.h）：
--     +0x0C moves[4] (u16×4)，+0x24 pp[4] (u8×4)，+0x2A level。
--   战斗双方 gBattleMons 实测 0x020247E0，结构 0x58B/battler（docs/30 BUG-10）。
--   敌方位 battler 1 = 0x020247E0 + 0x58 = 0x02024838
--     moves = 0x02024844，pp = 0x0202485C。
--   在战斗主菜单出现后、选择逃跑前，把 4 个招式槽与 PP 都写成香甜气息。
--
-- 用法（用户真实存档，Route110 x4 y41，队首蛇纹熊）：
--   python bot/run.py POKEMON_RUBY_AXVJ00 battle_sweet_scent \
--     --save roms/outputs/POKEMON_RUBY_AXVJ00_translated.sav --timeout 900
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

local WILD = 0x083786D0
local PLAYER_BM = 0x020247E0
local ENEMY_BM = 0x020247E0 + 0x58
local ENEMY_MOVES = ENEMY_BM + 0x0C
local ENEMY_PP = ENEMY_BM + 0x24
local MOVE_SWEET_SCENT = 230          -- 0x00E6
local LV50 = 0x002B3232               -- min=50 max=50 species=43

L.preamble(api)
api.shot("ss_ov")

-- ── 固定 Route110 land 遇敌表：12 槽全部 走路草 Lv50 ──────────────────────
api.pokecart{
    { addr = WILD + 0x00, width = 4, value = LV50, note = "slot0 sp=43 lv50" },
    { addr = WILD + 0x04, width = 4, value = LV50, note = "slot1 sp=43 lv50" },
    { addr = WILD + 0x08, width = 4, value = LV50, note = "slot2 sp=43 lv50" },
    { addr = WILD + 0x0C, width = 4, value = LV50, note = "slot3 sp=43 lv50" },
    { addr = WILD + 0x10, width = 4, value = LV50, note = "slot4 sp=43 lv50" },
    { addr = WILD + 0x14, width = 4, value = LV50, note = "slot5 sp=43 lv50" },
    { addr = WILD + 0x18, width = 4, value = LV50, note = "slot6 sp=43 lv50" },
    { addr = WILD + 0x1C, width = 4, value = LV50, note = "slot7 sp=43 lv50" },
    { addr = WILD + 0x20, width = 4, value = LV50, note = "slot8 sp=43 lv50" },
    { addr = WILD + 0x24, width = 4, value = LV50, note = "slot9 sp=43 lv50" },
    { addr = WILD + 0x28, width = 4, value = LV50, note = "slot10 sp=43 lv50" },
    { addr = WILD + 0x2C, width = 4, value = LV50, note = "slot11 sp=43 lv50" },
}

-- ── 在 Route110 草地遇敌（用户存档坐标 4,41）──────────────────────────────
api.hunt{ dir = "UP", x = 4, y = 41, steps = 80, timeout = 240 }
api.await{ any_of = { 0x0000, 0xBF40 }, timeout = 1500, tag = "battle" }
api.burst("ss_transition", 20, 8)

-- ── 开场台词推到主菜单 ─────────────────────────────────────────────────────
for i = 1, 3 do
    api.tap("A", 4, 40)
    api.burst(string.format("ss_intro%d", i), 10, 8)
end

-- 开场台词推完后 A 可能直接落进招式列表；先 B 退回行动菜单。
api.tap("B", 4, 40)
api.shot("ss_menu")

-- ── 固定敌方招式：4 槽全香甜气息，PP=30 ───────────────────────────────────
api.poke{
    { addr = ENEMY_MOVES + 0, width = 4, value = 0x00E600E6, note = "enemy moves 0/1 = Sweet Scent" },
    { addr = ENEMY_MOVES + 4, width = 4, value = 0x00E600E6, note = "enemy moves 2/3 = Sweet Scent" },
    { addr = ENEMY_PP,        width = 4, value = 0x1E1E1E1E, note = "enemy PP = 30" },
}
api.probe{ addr = ENEMY_BM, len = 0x58, tag = "enemy_battlemon" }
api.probe{ addr = PLAYER_BM, len = 0x58, tag = "player_battlemon" }
api.shot("ss_menu_after_poke")

-- ── 先让对手出招：战斗 → 第 1 招 ─────────────────────────────────────────
-- 走路草 Lv50 速度高于 Lv4 蛇纹熊，会先放香甜气息；随后才轮到我方。
api.tap("A", 4, 60)                 -- 战斗 → 招式列表
api.burst("ss_moves", 12, 8)
api.shot("ss_move_list")
api.tap("A", 4, 60)                 -- 第 1 招
api.burst("ss_turn", 90, 4)         -- 对方香甜气息 + 我方出招：抓红框下移
api.shot("ss_turn_settled")

-- 回合结束回主菜单（部分流程会停在招式列表，先 B 退回）
api.tap("B", 4, 40)
api.burst("ss_turn_back", 20, 6)
api.shot("ss_turn_back_settled")

-- ── 选「逃跑」：主菜单 2×2，にげる = DOWN + RIGHT ──────────────────────────
api.tap("DOWN", 4, 24)
api.tap("RIGHT", 4, 24)
api.burst("ss_on_flee", 6, 6)
api.shot("ss_on_flee_settled")

-- ── 逃跑：失败时对方再放香甜气息，随后回到主菜单（抓四格变黑/变白）──────
api.tap("A", 4, 60)
api.burst("ss_flee_msg", 90, 4)     -- 逃跑结果 + 对方出招过程
api.shot("ss_flee_msg_settled")
api.burst("ss_after_move", 90, 4)   -- 出招后 / 菜单回归
api.shot("ss_after_move_settled")

return api.S
