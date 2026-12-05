-- ============================================================================
-- battle_sweet_scent.lua — 固定对手：走路草 Lv100，只会「香甜气息」
--
-- 目的（2026-12-06 用户要求）：
--   1) 固定对方物种 = 走路草（内部 species 43）
--   2) 固定对方等级 = 100（遇敌表 min/max 都写 100，方便对 Lv4 蛇纹熊逃跑失败）
--   3) 固定对方招式 = 只有香甜气息（move 230），用于复现：
--      ① 对方使用香甜气息后，战斗菜单红色边框下移；
--      ② 我方（Lv4/5 蛇纹熊）逃跑失败时，四格菜单偶发变黑/变白。
--
-- 固定物种/等级的实现：
--   Route110（map 0:25）land 遇敌表 0x083786D0 的 12 个槽全部写成
--   min=max=100、species=43。ChooseWildMonIndex_Land() 无论 RNG 落哪档
--   都取到同一只，随机性被消灭（docs/POKEMON_RUBY_AXVJ00/60-固定遇敌方案.md）。
--   使用 api.pokecart 写 ROM 域，退出即失效，不产生 ROM 副本。
--
-- 固定招式的实现（2026-12-06 静态定位）：
--   struct BattlePokemon（pokeruby include/pokemon.h）：
--     +0x0C moves[4] (u16×4)，+0x24 pp[4] (u8×4)，+0x2A level。
--   战斗双方 gBattleMons 实测 0x020247E0，结构 0x58B/battler（docs/30 BUG-10）。
--   敌方位 battler 1 = 0x020247E0 + 0x58 = 0x02024838
--     moves = 0x02024844，pp = 0x0202485C。
--   ★ 必须在**对手选招之前**写：Gen3 对手在战斗主菜单出现的瞬间就锁定
--     本回合行动（AI_ChooseMoveOrAction）。20261206T021540 那轮只在菜单
--     出现后写，对手已锁了「吸取」，Lv100 一招把 18HP 蛇纹熊打濒死，
--     后面全是濒死换人，根本没进「逃跑失败→四格」。
--     现在开场台词第一段后、主菜单前先写一次（此时 BattlePokemon 已初始化），
--     主菜单出现后再补写一次兜底。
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
local LV100 = 0x002B6464               -- min=100 max=100 species=43

L.preamble(api)
api.shot("ss_ov")

-- ── 固定 Route110 land 遇敌表：12 槽全部 走路草 Lv100 ──────────────────────
api.pokecart{
    { addr = WILD + 0x00, width = 4, value = LV100, note = "slot0 sp=43 lv100" },
    { addr = WILD + 0x04, width = 4, value = LV100, note = "slot1 sp=43 lv100" },
    { addr = WILD + 0x08, width = 4, value = LV100, note = "slot2 sp=43 lv100" },
    { addr = WILD + 0x0C, width = 4, value = LV100, note = "slot3 sp=43 lv100" },
    { addr = WILD + 0x10, width = 4, value = LV100, note = "slot4 sp=43 lv100" },
    { addr = WILD + 0x14, width = 4, value = LV100, note = "slot5 sp=43 lv100" },
    { addr = WILD + 0x18, width = 4, value = LV100, note = "slot6 sp=43 lv100" },
    { addr = WILD + 0x1C, width = 4, value = LV100, note = "slot7 sp=43 lv100" },
    { addr = WILD + 0x20, width = 4, value = LV100, note = "slot8 sp=43 lv100" },
    { addr = WILD + 0x24, width = 4, value = LV100, note = "slot9 sp=43 lv100" },
    { addr = WILD + 0x28, width = 4, value = LV100, note = "slot10 sp=43 lv100" },
    { addr = WILD + 0x2C, width = 4, value = LV100, note = "slot11 sp=43 lv100" },
}

-- ── 在 Route110 草地遇敌（用户存档坐标 4,41）──────────────────────────────
api.hunt{ dir = "UP", x = 4, y = 41, steps = 80, timeout = 240 }
api.await{ any_of = { 0x0000, 0xBF40 }, timeout = 1500, tag = "battle" }
api.burst("ss_transition", 20, 8)

-- ── 开场台词推到主菜单 ─────────────────────────────────────────────────────
api.tap("A", 4, 40)
api.burst("ss_intro1", 10, 8)

-- ★ 对手选招前写死招式：此时 BattlePokemon 已被战斗场景初始化，
--   而主菜单（对手锁定行动的时刻）还没出现。见文件头说明。
api.probe{ addr = ENEMY_BM, len = 0x30, tag = "enemy_intro" }
api.poke{
    { addr = ENEMY_MOVES + 0, width = 4, value = 0x00E600E6, note = "enemy moves 0/1 = Sweet Scent (intro)" },
    { addr = ENEMY_MOVES + 4, width = 4, value = 0x00E600E6, note = "enemy moves 2/3 = Sweet Scent (intro)" },
    { addr = ENEMY_PP,        width = 4, value = 0x1E1E1E1E, note = "enemy PP = 30 (intro)" },
}
api.probe{ addr = ENEMY_BM, len = 0x30, tag = "enemy_intro_after_poke" }

for i = 2, 3 do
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
-- 走路草 Lv100 速度高于 Lv4 蛇纹熊，会先放香甜气息；随后才轮到我方。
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
-- 第一次香甜气息后回菜单：逐帧抓红框（用户报告边框下移）
api.burst("ss_menu1_dense", 60, 1)
api.shot("ss_menu1_dense_settled")

-- ── 选「逃跑」：主菜单 2×2，にげる = DOWN + RIGHT ──────────────────────────
api.tap("DOWN", 4, 24)
api.tap("RIGHT", 4, 24)
api.burst("ss_on_flee", 6, 6)
api.shot("ss_on_flee_settled")

-- ── 逃跑：失败时对方再放香甜气息，随后回到主菜单（抓四格变黑/变白）──────
-- 用 A 推进消息（与用户实机操作一致；B 会把菜单状态退回招式表）。
api.tap("A", 4, 60)
api.burst("ss_flee_msg", 40, 3)     -- 「无法逃走！」
api.shot("ss_flee_msg_settled")

api.tap("A", 4, 60)                  -- 关掉「无法逃走」，对手出第二招
api.burst("ss_enemy2_dense", 120, 1) -- 第二次香甜气息 + 效果消息：逐帧
api.shot("ss_enemy2_settled")

api.tap("A", 4, 60)                  -- 关掉效果消息 -> 四格菜单
api.burst("ss_menu_dense", 90, 1)    -- 四格菜单重绘：逐帧找黑白帧
api.shot("ss_menu_dense_settled")
api.burst("ss_after_move", 60, 2)    -- 菜单回归
api.shot("ss_after_move_settled")

return api.S
