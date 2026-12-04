-- ============================================================================
-- _probe_sum_ud.lua — 测摘要页里 UP / DOWN 是否切换宝可梦（BUG-29 复现）
--   m2(ODDIS) 进摘要 page0 → DOWN x3 → UP x3，全程连帧
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")
    api.tap("DOWN", 4, 30)            -- 选到第 2 只
    api.shot("slot2")
    api.tap("A", 4, 60)
    api.tap("A", 4, 130)
    api.burst("m2_enter", 10, 8)
    api.shot("m2_page0")

    for i = 1, 3 do
        api.tap("DOWN", 4, 40)
        api.burst(string.format("ud_down%d", i), 10, 6)
        api.shot(string.format("after_down%d", i))
    end
    for i = 1, 3 do
        api.tap("UP", 4, 40)
        api.burst(string.format("ud_up%d", i), 10, 6)
        api.shot(string.format("after_up%d", i))
    end
    api.shot("ud_end")
    for _ = 1, 2 do api.tap("B", 4, 45) end
    api.shot("done")
end

return L.make_scene(L.MENU.POKEMON, "pokemon", body)
