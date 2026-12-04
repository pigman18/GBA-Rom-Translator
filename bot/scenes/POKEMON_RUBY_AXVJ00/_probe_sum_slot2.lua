-- ============================================================================
-- _probe_sum_slot2.lua — BUG-28 附带验证：短名字（6 个半角 = 48px）时
-- 摘要信息页的 ♂/♀ 是否仍然打印（NAME_LEFT=2 + GetStringWidth 推算 grid=6 → x64）。
-- 路线：START → ポケモン → 队伍列表 → DOWN 到第 2 只（ODDIS）→ A(DoWhat) → A(查看能力)
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")
    api.tap("DOWN", 4, 30)
    api.shot("slot2_selected")
    api.tap("A", 4, 60)          -- DoWhat 菜单
    api.shot("dowhat")
    api.tap("A", 4, 130)         -- 查看能力
    api.burst("summary_enter", 10, 8)
    api.shot("summary_slot2")
    for _ = 1, 2 do api.tap("B", 4, 45) end
    api.shot("done")
end

return L.make_scene(L.MENU.POKEMON, "pokemon", body)
