-- ============================================================================
-- _probe_tab_back.lua — 只切页不打开详情：信息页 → 对战技能列表 → 回信息页
--   检查 C 行「Lv」标签是否在切页往返后消失（隔离 BUG-44 详情页因素）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)
    api.shot("info_before")

    for i = 2, 3 do
        api.tap("RIGHT", 4, 45)
        api.burst(string.format("tab%d", i), 10, 6)
    end
    api.shot("list")

    for i = 1, 3 do
        api.tap("LEFT", 4, 45)
        api.burst(string.format("back%d", i), 10, 6)
    end
    api.shot("info_after")

    for _ = 1, 2 do api.tap("B", 4, 45) end
end

return L.make_scene(L.MENU.POKEMON, "probe_tab_back", body)
