-- ============================================================================
-- _probe_summary_ability.lua — 稳定停在摘要「宝可梦能力」页，供层图/VRAM 取证
--
-- 背景：pokemon_menu 的 shot 在翻页瞬间抓图，png 与 vram dump 会差一页
--   （png 是能力页、vram 还是信息页的 BG3）。这里翻到能力页后多等两段，
--   连续 shot 两次，取第二次的 vram 做层图。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.tap("A", 4, 60)                 -- 队伍列表 → DoWhat
    api.burst("party_action", 8, 6)
    api.tap("A", 4, 130)                -- 查看能力
    api.burst("summary_enter", 12, 8)
    api.wait(60)
    api.shot("summary_info")

    api.tap("RIGHT", 4, 45)             -- 信息页 → 能力页
    api.wait(120)
    api.shot("summary_ability_a")
    api.wait(120)
    api.shot("summary_ability_b")
end

return L.make_scene(L.MENU.POKEMON, "pokemon", body)
