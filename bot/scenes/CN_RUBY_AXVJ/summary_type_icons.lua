-- ============================================================================
-- summary_type_icons.lua — 摘要招式列表的属性图标（sprite 类型资产）
--
-- 目的：进摘要 page2「对战技能」/ page3「华丽大赛技能」，拍每行行首的类型图标，
--       对照 origin / CN / translated。save 用 summary_type_icons.sav
--       （复制自 contest_status_roundtrip.sav：火焰鸡，4 个招式，类型图标齐全）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)
    api.shot("info")

    for i = 1, 2 do
        api.tap("RIGHT", 4, 45)
        api.burst("battle_tab" .. i, 8, 6)
    end
    api.shot("battle_types")

    api.tap("RIGHT", 4, 45)
    api.burst("contest_tab", 8, 6)
    api.shot("contest_types")

    for _ = 1, 2 do api.tap("B", 4, 45) end
end

return L.make_scene(L.MENU.POKEMON, "summary_type_icons", body)
