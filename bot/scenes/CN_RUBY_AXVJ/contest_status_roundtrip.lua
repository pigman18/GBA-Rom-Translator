-- ============================================================================
-- contest_status_roundtrip.lua — 查看技能详情后返回列表的状态框/图标往返
--
-- 目的：对比日版 / 美版汉化 / 本产物在「对战技能」「华丽大赛技能」两页
--       查看招式详情（状态框暂时隐藏）→ 返回列表（应恢复状态框/图标）时，
--       状态框/状态图标是否正确恢复。
--
-- 前提存档：带异常状态的怪（默认 contest_status_roundtrip.sav，火焰鸡麻痹）。
-- 每一步 shot 都带五件套，便于分离 BG3/图标层。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)
    api.shot("info")

    -- page2：对战技能
    for i = 1, 2 do
        api.tap("RIGHT", 4, 45)
        api.burst("battle_tab" .. i, 8, 6)
    end
    api.shot("battle_list_before")
    api.tap("A", 4, 2)
    api.burst("battle_detail", 30, 1)
    api.shot("battle_detail")
    api.tap("B", 4, 30)
    api.burst("battle_list_after", 20, 2)
    api.shot("battle_list_after")

    -- page3：华丽大赛技能
    api.tap("RIGHT", 4, 45)
    api.burst("contest_tab", 8, 6)
    api.shot("contest_list_before")
    api.tap("A", 4, 2)
    api.burst("contest_detail", 30, 1)
    api.shot("contest_detail")
    api.tap("B", 4, 30)
    api.burst("contest_list_after", 20, 2)
    api.shot("contest_list_after")

    for _ = 1, 2 do api.tap("B", 4, 45) end
end

return L.make_scene(L.MENU.POKEMON, "contest_status_roundtrip", body)