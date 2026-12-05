-- ============================================================================
-- _probe_sum_egg.lua — BUG-29 复现：队伍第 3 只（蛋）的摘要页
--   目的① 单独看蛋时左下名字行「精灵球 + 名字」到底画了什么（origin 对照）
--   目的② 前后翻页（RIGHT x3 再 LEFT x3）是否留下残影
-- 路线：START → ポケモン → 队伍列表 → DOWN x2 → A(DoWhat) → A(查看能力)
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")
    for i = 1, 3 do
        api.tap("DOWN", 4, 30)
        api.shot(string.format("sel%d", i + 1))
    end
    api.shot("egg_selected")
    api.tap("A", 4, 60)          -- DoWhat
    api.shot("dowhat")
    api.tap("A", 4, 130)         -- 查看能力
    api.burst("egg_summary_enter", 10, 8)
    api.shot("egg_page0")
    for i = 2, 4 do
        api.tap("RIGHT", 4, 45)
        api.burst(string.format("egg_right%d_f", i), 10, 6)
        api.shot(string.format("egg_page%d", i))
    end
    api.tap("LEFT", 4, 45)
    api.burst("egg_backA_f", 10, 6)
    api.shot("egg_back1")
    for i = 2, 3 do
        api.tap("LEFT", 4, 45)
        api.burst(string.format("egg_back%d_f", i), 10, 6)
        api.shot(string.format("egg_back%d", i))
    end
    for _ = 1, 2 do api.tap("B", 4, 45) end
    api.shot("done")
end

return L.make_scene(L.MENU.POKEMON, "pokemon", body)
