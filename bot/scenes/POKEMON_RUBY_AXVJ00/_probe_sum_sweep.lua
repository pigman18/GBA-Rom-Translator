-- ============================================================================
-- _probe_sum_sweep.lua — BUG-29 全队轮扫
--   对队伍 6 只依次：A(DoWhat) → A(查看能力) → RIGHT x3 → B,B → DOWN 到下一只
--   目的：把「蛋」前面每只的状态都走一遍，抓蛋页 line2（球右侧）是否残留
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")

    for mon = 1, 6 do
        api.shot(string.format("m%d_party", mon))
        api.tap("A", 4, 60)
        api.shot(string.format("m%d_dowhat", mon))
        api.tap("A", 4, 130)
        api.burst(string.format("m%d_enter", mon), 10, 8)
        api.shot(string.format("m%d_page1", mon))
        for p = 2, 4 do
            api.tap("RIGHT", 4, 45)
            api.burst(string.format("m%d_right%d", mon, p), 6, 6)
            api.shot(string.format("m%d_page%d", mon, p))
        end
        for _ = 1, 3 do api.tap("LEFT", 4, 30) end
        api.shot(string.format("m%d_back1", mon))
        for _ = 1, 2 do api.tap("B", 4, 45) end
        api.shot(string.format("m%d_back_party", mon))
        if mon < 6 then
            api.tap("DOWN", 4, 30)
        end
    end
    api.shot("done")
end

return L.make_scene(L.MENU.POKEMON, "pokemon", body)
