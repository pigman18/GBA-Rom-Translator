-- ============================================================================
-- _probe_summary_pages.lua — 摘要四页固定标签取证（信息/能力/对战技能/华丽大赛技能）
--
-- 目的：用 summary_type_icons.sav（火焰鸡，4 个招式）逐页停稳后抓帧，
--       验收 gfx + 四页 map 的固定标签汉化；每页连续两次 shot，取第二次的
--       VRAM（BOT_VRAM_POST）与截图同相位。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)
    api.wait(60)
    api.shot("summary_info")

    api.tap("RIGHT", 4, 45)
    api.wait(120)
    api.shot("summary_ability_a")
    api.wait(120)
    api.shot("summary_ability_b")

    api.tap("RIGHT", 4, 45)
    api.wait(120)
    api.shot("summary_moves_a")
    api.wait(120)
    api.shot("summary_moves_b")

    api.tap("RIGHT", 4, 45)
    api.wait(120)
    api.shot("summary_contest_a")
    api.wait(120)
    api.shot("summary_contest_b")
end

return L.make_scene(L.MENU.POKEMON, "summary_type_icons", body)
