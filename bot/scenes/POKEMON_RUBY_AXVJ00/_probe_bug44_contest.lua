-- ============================================================================
-- _probe_bug44_contest.lua — BUG-44 续：华丽大赛技能页（page 3）
--   信息页 → RIGHT×3 到华丽大赛页；抓列表页和按 A 后的详情页。
--   probe：页号、任务记录、BG1 框 map、BG0/BG3 状态行。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function probes(api, tag)
    api.probe{ addr = 0x02018000, len = 32, tag = tag .. "_state" }
    api.probe{ addr = 0x03004A78, len = 64, tag = tag .. "_task" }
    api.probe{ addr = 0x03004A50, len = 400, tag = tag .. "_tasks" }
    api.probe{ addr = 0x06005800 + 13 * 64, len = 32, tag = tag .. "_bg1r13" }
    api.probe{ addr = 0x0600F000 + 18 * 64, len = 40, tag = tag .. "_bg0r18" }
    api.probe{ addr = 0x0600E000 + 19 * 64, len = 20, tag = tag .. "_bg3r19" }
end

local function body(api)
    api.burst("party_enter", 10, 6)
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)

    for i = 2, 4 do
        api.tap("RIGHT", 4, 45)
        api.burst(string.format("tab%d", i), 10, 6)
    end
    api.shot("contest_list")
    probes(api, "contest_list")

    api.tap("A", 4, 2)
    api.burst("contest_detail", 30, 1)
    api.shot("contest_detail")
    probes(api, "contest_detail")

    for _ = 1, 2 do api.tap("B", 4, 45) end
end

return L.make_scene(L.MENU.POKEMON, "probe_bug44_contest", body)