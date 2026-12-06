-- ============================================================================
-- _probe_bug44_switch.lua — BUG-44 续：信息页 UP/DOWN 切换宝可梦
--   第 1 只（梦歌仙人掌，有まひ）→ DOWN 切到下一只（蘑蘑菇，无状态）。
--   检查：① 种族名行是否残留上一只（/サボテン…）；
--         ② 状态小框 BG3 rows18/19 是否残留白胶囊。
--   默认存档：_probe_bug44_user.sav（主存档副本）
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function probes(api, tag)
    api.probe{ addr = 0x0202322C, len = 40, tag = tag .. "_buf" }
    api.probe{ addr = 0x0600F000 + 14 * 64, len = 24, tag = tag .. "_bg0r14" }
    api.probe{ addr = 0x0600F000 + 15 * 64, len = 24, tag = tag .. "_bg0r15" }
    api.probe{ addr = 0x0600E000 + 18 * 64, len = 40, tag = tag .. "_bg3r18_19" }
end

local function body(api)
    api.burst("party_enter", 10, 6)
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)
    api.shot("m1")
    probes(api, "m1")

    for i = 1, 3 do
        api.tap("DOWN", 4, 30)
        api.burst(string.format("down%d", i), 10, 6)
        api.shot(string.format("m%d", i + 1))
        probes(api, string.format("m%d", i + 1))
    end

    for _ = 1, 2 do api.tap("B", 4, 45) end
end

return L.make_scene(L.MENU.POKEMON, "probe_bug44_switch", body)
