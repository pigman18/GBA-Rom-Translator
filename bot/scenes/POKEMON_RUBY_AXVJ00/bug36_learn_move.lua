-- ============================================================================
-- bug36_learn_move.lua — BUG-36：技能学习队伍列表状态文本（おぼえられる！）
--
-- 流程：背包 → 招式学习器口袋 → DOWN N 选 TM/HM → A 子菜单 → A 使用
--       → A 翻过提示页 → A「是」→ 进入「要让哪只宝可梦学习？」队伍列表。
-- 参数：
--   LEARN_TM_DOWN    TM 口袋内 DOWN 次数（默认 5 = TM37 沙暴）
--   LEARN_PARTY_DOWN 队伍列表内 DOWN 次数（默认 0）
--
-- ⚠ 默认存档 Route118_68-7.sav 不一定有 TM；用用户存档跑时显式传：
--   python bot/run.py POKEMON_RUBY_AXVJ00 bug36_learn_move \
--     --save work/_bug34_user_test.sav
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    local tm_down = tonumber(os.getenv("LEARN_TM_DOWN") or "5")
    local party_down = tonumber(os.getenv("LEARN_PARTY_DOWN") or "0")

    api.shot("bag_open")
    api.tap("RIGHT", 4, 40)       -- items -> balls
    api.tap("RIGHT", 4, 40)       -- balls -> TMs
    for _ = 1, tm_down do api.tap("DOWN", 4, 20) end
    api.shot("tm_selected")

    api.tap("A", 4, 50)           -- item submenu
    api.shot("tm_sub")
    api.tap("A", 4, 60)           -- 使用 → 「已启动招式学习器！」
    api.shot("tm_use")
    api.tap("A", 4, 50)           -- 「里面记录着…！」
    api.shot("tm_page1")
    api.tap("A", 4, 50)           -- 「要让宝可梦学会…吗？」是/否
    api.shot("tm_page2")
    api.tap("A", 4, 60)           -- 选「是」→ 队伍列表
    api.shot("learn_party")

    for _ = 1, party_down do api.tap("DOWN", 4, 25) end
    api.shot("learn_selected")
    api.tap("A", 4, 80)
    api.shot("learn_result")
end

return L.make_scene(L.MENU.BAG, "bug36_learn_move", body)
