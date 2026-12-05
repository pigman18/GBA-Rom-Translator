-- ============================================================================
-- _probe_sum_egg2.lua — BUG-29 真实路径复现：
--   ① 先看第 1 只（刺球仙人掌）的摘要并翻两页（让名字行被画过）
--   ② 退出回队伍列表，再选第 3 只（蛋）进摘要
--   目的：蛋页 line2（球 + 种族名）不打字时，是否残留上一只的字模
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")

    -- ① 第 1 只：进摘要 → 翻到第 3 页 → 翻回第 1 页
    api.tap("A", 4, 60)
    api.shot("mon1_dowhat")
    api.tap("A", 4, 130)
    api.burst("mon1_summary_enter", 10, 8)
    api.shot("mon1_page0")
    for i = 2, 3 do
        api.tap("RIGHT", 4, 45)
        api.burst(string.format("mon1_right%d_f", i), 6, 6)
        api.shot(string.format("mon1_page%d", i))
    end
    for i = 2, 1, -1 do
        api.tap("LEFT", 4, 45)
        api.burst(string.format("mon1_left%d_f", i), 6, 6)
    end
    api.shot("mon1_back0")
    for _ = 1, 2 do api.tap("B", 4, 45) end
    api.shot("back_to_party")

    -- ② 选第 3 只（蛋）→ 摘要 page0
    for i = 1, 3 do
        api.tap("DOWN", 4, 25)
        api.shot(string.format("egg_sel%d", i + 1))
    end
    api.tap("A", 4, 60)
    api.shot("egg_dowhat")
    api.tap("A", 4, 130)
    api.burst("egg_summary_enter", 10, 8)
    api.shot("egg_page0_after_mon1")
    for _ = 1, 2 do api.tap("B", 4, 45) end
    api.shot("done")
end

return L.make_scene(L.MENU.POKEMON, "pokemon", body)
