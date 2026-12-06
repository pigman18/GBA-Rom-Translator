-- ============================================================================
-- _probe_bug43_accuracy.lua — BUG-43：对战技能页 100→95 命中残影
--
-- 用户 2026-12-06 实机：蘑蘑菇「对战技能」页打开详情后，光标从「吸取」
-- (命中 100) 下移到「撞击」(命中 95)，旧「1」的下半片残留。
--
-- 与 bug42 场景的差别：打开详情后**只按 DOWN**，不再按 A；用户就是这样
-- 切换招式的，A 会把招式列表重排，反而抓不到 100→95 的稳定帧。
--
-- 默认存档：bug39_oddish_name_v2.sav（蘑蘑菇 Lv18）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")

    -- 队伍列表 DOWN 1 选蘑蘑菇。
    api.tap("DOWN", 4, 26)
    api.shot("select_shroomish")

    -- A → 要做什么 → A 查看能力
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.shot("party_action_menu")
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)
    api.shot("summary_page1")

    -- RIGHT 翻到第 3 页「对战技能」
    for i = 2, 4 do
        api.tap("RIGHT", 4, 45)
        api.burst(string.format("summary_tab%d", i), 10, 6)
        api.shot(string.format("summary_tab%d_settled", i))
    end
    api.tap("LEFT", 4, 45)
    api.shot("summary_moves")
    api.burst("summary_moves_dense", 12, 4)

    -- 打开详情：光标默认在「吸取」。
    api.tap("A", 4, 2)
    api.burst("detail_move1", 30, 1)
    api.shot("detail_move1")

    -- 只按 DOWN，让详情自动跟随光标：吸取(100) → 撞击(95) →
    -- 麻痹粉(75) → 寄生种子(90)。
    for i = 2, 4 do
        api.tap("DOWN", 4, 30)
        api.burst(string.format("detail_move%d", i), 30, 1)
        api.shot(string.format("detail_move%d", i))
    end

    -- 再 UP 回撞击，验证反向 90→75→95 不残留。
    api.tap("UP", 4, 30)
    api.burst("detail_back3", 30, 1)
    api.shot("detail_back3")
    api.tap("UP", 4, 30)
    api.burst("detail_back2", 30, 1)
    api.shot("detail_back2")

    -- 退回队伍列表。
    for _ = 1, 2 do api.tap("B", 4, 45) end
    api.shot("back_to_party")
end

return L.make_scene(L.MENU.POKEMON, "_probe_bug43_accuracy", body)