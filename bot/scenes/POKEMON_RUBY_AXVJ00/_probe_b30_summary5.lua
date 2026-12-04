-- ============================================================================
-- _probe_b30_summary5.lua — BUG-30 后续：验证第 6 只（未改名）摘要昵称行
--
-- 用途：pokemon_menu 只对队首（slot0，自定义昵称）开摘要，看不见
--       未改名怪的「昵称行」是否被 MonName_ForDisplay 换成中文。
--       这里 DOWN×5 走到 slot5（ノクタス / 梦歌仙人掌），再进摘要。
-- 期望：摘要左栏 Lv5 行显示「梦歌仙人掌」，而不是片假名 ノクタス；
--       队伍菜单不黑屏。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")
    for _ = 1, 5 do api.tap("DOWN", 4, 30) end
    api.shot("party_sel6")
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.shot("party_action_menu")
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)
    api.shot("summary_ability")
    for i = 2, 4 do
        api.tap("RIGHT", 4, 45)
        api.burst(string.format("summary_tab%d_f", i), 10, 6)
        api.shot(string.format("summary_tab%d", i))
    end
end

return L.make_scene(L.MENU.POKEMON, "probe_b30_summary5", body)
