-- ============================================================================
-- bug42_summary_move_detail.lua — BUG-42：摘要「对战技能」页按 A 详情闪没
--
-- 用户 2026-12-06 实机截图（mGBA 帧 2442/5506）：蘑蘑菇 Lv18，摘要「对战技能」
-- 页选中「吸取」；按 A 后左下角「威力 20 / 命中 100」和右侧招式描述只闪一下，
-- 随即被清掉，无法停留查看。
--
-- 场景：START → ポケモン → 第 1 只蘑蘑菇 → 查看能力 → RIGHT 翻到「对战技能」
--       → 选中「吸取」按 A，连帧抓详情出现/消失的瞬间。
--
-- 默认存档：bug39_oddish_name_v2.sav（第 1 只蘑蘑菇 Lv18）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")

    -- 队伍列表光标默认在上一只/当前怪；DOWN 1 选第 1 行蘑蘑菇（菇菇菇 Lv18）。
    api.tap("DOWN", 4, 26)
    api.shot("select_shroomish")

    -- A → 要做什么 → A 查看能力
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.shot("party_action_menu")
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)
    api.shot("summary_page1")

    -- RIGHT 翻页：page2 / page3（对战技能）/ page4（华丽大赛）
    for i = 2, 4 do
        api.tap("RIGHT", 4, 45)
        api.burst(string.format("summary_tab%d", i), 10, 6)
        api.shot(string.format("summary_tab%d_settled", i))
    end

    -- 回到第 3 页「对战技能」
    api.tap("LEFT", 4, 45)
    api.shot("summary_moves")
    api.burst("summary_moves_dense", 12, 4)

    -- 选中第 1 招「吸取」，按 A 看详情：连抓 30 帧，抓「闪一下」。
    api.tap("A", 4, 2)
    api.burst("move_detail_a1", 30, 1)
    api.shot("move_detail_a1_settled")

    -- 再按一次 A，看详情是否被清掉
    api.tap("A", 4, 2)
    api.burst("move_detail_a2", 20, 1)
    api.shot("move_detail_a2_settled")

    -- 换到第 2 招「撞击」，再按 A
    api.tap("DOWN", 4, 30)
    api.shot("move2")
    api.tap("A", 4, 2)
    api.burst("move_detail_move2", 30, 1)
    api.shot("move_detail_move2_settled")

    -- 第 3 招「麻痹粉」/ 第 4 招「寄生种子」：抓威力命中重绘与标签残留
    api.tap("DOWN", 4, 30)
    api.shot("move3")
    api.tap("A", 4, 2)
    api.burst("move_detail_move3", 30, 1)
    api.shot("move_detail_move3_settled")
    if api.probe then
        api.probe{ addr = 0x020231F0, len = 32, tag = "move3_str" }
    end

    api.tap("DOWN", 4, 30)
    api.shot("move4")
    api.tap("A", 4, 2)
    api.burst("move_detail_move4", 30, 1)
    api.shot("move_detail_move4_settled")
    if api.probe then
        api.probe{ addr = 0x020231F0, len = 32, tag = "move4_str" }
    end

    -- 退回：摘要 → 要做什么 → 队伍列表；make_scene 统一收尾。
    for _ = 1, 2 do api.tap("B", 4, 45) end
    api.shot("back_to_party")
end

return L.make_scene(L.MENU.POKEMON, "bug42", body)