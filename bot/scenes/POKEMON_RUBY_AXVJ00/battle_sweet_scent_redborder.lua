-- ============================================================================
-- battle_sweet_scent_redborder.lua — BUG-34 场景 1：我方正常出招（比对手慢）
--
-- 用户 2026-12-06 描述：
--   我方选正常招式 → 我方速度慢 → 对手先使出香甜气息 → 战斗菜单红框下移。
--   本场景只做这一件事：固定对手（走路草 Lv100、只会香甜气息），选第 1 招，
--   然后从出招到菜单回归全程逐帧采集。
--
-- ★ 规则（用户明确）：只允许固定对方物种/等级/招式。
--   不做任何额外的内存写入——不写玩家 HP/队伍/速度，不做濒死测试。
--   抓不到就重复跑本场景，不改存档、不加测试补丁。
--
-- 固定物种/等级：Route110（map 0:25）land 遇敌表 0x083786D0 的 12 槽
--   全部写 species=43、min=max=100（0x002B6464），api.pokecart 写 ROM 域。
-- 固定招式：BattlePokemon（gBattleMons 0x020247E0，敌 battler1=+0x58）：
--   moves=+0x0C、pp=+0x24。必须在对手选招前写（开场台词第一段后先写一次，
--   主菜单出现后补写一次兜底），否则对手锁到原招式（吸取）。
--
-- 用法：
--   python bot/run.py POKEMON_RUBY_AXVJ00 battle_sweet_scent_redborder \
--     --save work/_bug34_user_test.sav --timeout 900
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

local WILD = 0x083786D0
local ENEMY_BM = 0x020247E0 + 0x58
local ENEMY_MOVES = ENEMY_BM + 0x0C
local ENEMY_PP = ENEMY_BM + 0x24
local LV100 = 0x002B6464               -- min=100 max=100 species=43

L.preamble(api)
api.shot("rb_ov")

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

-- ── 遇敌 ───────────────────────────────────────────────────────────────────
api.hunt{ dir = "UP", x = 4, y = 41, steps = 200, timeout = 600 }
api.await{ any_of = { 0x0000, 0xBF40 }, timeout = 1500, tag = "battle" }
api.burst("rb_transition", 20, 8)

-- ── 开场台词；第一段后先写死敌方招式（对手选招前）─────────────────────────
api.tap("A", 4, 40)
api.burst("rb_intro1", 10, 8)
api.poke{
    { addr = ENEMY_MOVES + 0, width = 4, value = 0x00E600E6, note = "enemy moves 0/1 = Sweet Scent (intro)" },
    { addr = ENEMY_MOVES + 4, width = 4, value = 0x00E600E6, note = "enemy moves 2/3 = Sweet Scent (intro)" },
    { addr = ENEMY_PP,        width = 4, value = 0x1E1E1E1E, note = "enemy PP = 30 (intro)" },
}
for i = 2, 3 do
    api.tap("A", 4, 40)
    api.burst(string.format("rb_intro%d", i), 10, 8)
end

-- 开场台词推完后 A 可能落进招式表；先 B 退回行动菜单
api.tap("B", 4, 40)
api.shot("rb_menu")
api.poke{
    { addr = ENEMY_MOVES + 0, width = 4, value = 0x00E600E6, note = "enemy moves 0/1 = Sweet Scent (menu)" },
    { addr = ENEMY_MOVES + 4, width = 4, value = 0x00E600E6, note = "enemy moves 2/3 = Sweet Scent (menu)" },
    { addr = ENEMY_PP,        width = 4, value = 0x1E1E1E1E, note = "enemy PP = 30 (menu)" },
}
api.shot("rb_menu_after_poke")

-- ── 正常出招：战斗 → 第 1 招（我方慢，对手先香甜气息）────────────────────
api.tap("A", 4, 60)                 -- 战斗 → 招式表
api.burst("rb_moves", 12, 8)
api.shot("rb_move_list")
api.tap("A", 4, 60)                 -- 第 1 招

-- 出招→消息→我方出招→菜单回归：逐帧抓红框
api.burst("rb_turn_a", 150, 1)
api.tap("A", 4, 60)
api.burst("rb_turn_b", 150, 1)
api.tap("A", 4, 60)
api.burst("rb_turn_c", 150, 1)
api.shot("rb_end")

return api.S
