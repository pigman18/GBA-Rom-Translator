-- ============================================================================
-- _probe_sum_egg3.lua — BUG-29 最小复现路径：
--   第 1 只（刺球仙人掌）只看 page0（名字行被 12px 中文画满）→ 立刻 B,B 退出
--   → 选第 3 只（蛋）进摘要 page0
--   若蛋页 line2 不打字，则上一只的名字应留在 BG0 map 上 → 残影
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")

    api.tap("A", 4, 60)
    api.tap("A", 4, 130)
    api.burst("mon1_summary_enter", 10, 8)
    api.shot("mon1_page0")
    for _ = 1, 2 do api.tap("B", 4, 45) end
    api.shot("back_to_party")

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
