-- ============================================================================
-- _probe_sum_egg4.lua — BUG-29 快速连翻复现：蛋摘要页 RIGHT/LEFT 快速连打
--   目的：页面整屏重画没完成时，蛋页 line2 是否残留上一页/上一只的字模
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")
    for i = 1, 3 do api.tap("DOWN", 4, 25); api.shot(string.format("sel%d", i + 1)) end
    api.tap("A", 4, 60)
    api.tap("A", 4, 130)
    api.burst("egg_summary_enter", 10, 8)
    api.shot("egg_page0")

    -- 快速连翻 4 页（间隔 8 帧，不等整屏重画完）
    for i = 1, 4 do
        api.tap("RIGHT", 1, 8)
        api.burst(string.format("fast_right%d", i), 8, 4)
    end
    api.shot("fast_right_end")

    -- 快速连退 4 页回 page0
    for i = 1, 4 do
        api.tap("LEFT", 1, 8)
        api.burst(string.format("fast_left%d", i), 8, 4)
    end
    api.shot("fast_left_end")
    api.burst("settle", 20, 6)
    api.shot("egg_page0_again")

    for _ = 1, 2 do api.tap("B", 4, 45) end
    api.shot("done")
end

return L.make_scene(L.MENU.POKEMON, "pokemon", body)
