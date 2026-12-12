-- ============================================================================
-- _probe_summary_egg.lua — 蛋的摘要信息页（BG3 块 1 / 0x0600E800）取证
--
-- 背景：摘要信息页是 BG3 512×256，普通怪显示块 0（0xE000），蛋页显示块 1
--       （0xE800，见 docs/.../43-摘要三行布局复盘 §2.5）。JP 两块 map 分别是
--       0x087F0288 / 0x087F0894；本场景用 pokemon_menu.sav（队伍第 6 格是蛋）
--       走到蛋并进摘要，确认块 1 的红栏标签与动态文本。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    for _ = 1, 5 do api.tap("DOWN", 4, 30) end
    api.shot("party_egg_sel")
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.shot("party_action_menu")
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)
    api.wait(60)
    api.shot("egg_summary_info")
end

return L.make_scene(L.MENU.POKEMON, "pokemon", body)
