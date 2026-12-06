-- ============================================================================
-- _probe_bug44_roundtrip.lua — BUG-44：详情页状态框/图标隐藏后能否还原
--   信息页 → 对战技能列表 → A 开详情（框拉长/状态让位）→ B 关详情
--   → 列表应恢复「状态+まひ」→ LEFT 回信息页应仍完整。
--   同时 probe 状态图标 sprite（template 0x083975C8，struct 0x02020224）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)
    api.shot("info_before")

    for i = 2, 3 do
        api.tap("RIGHT", 4, 45)
        api.burst(string.format("tab%d", i), 10, 6)
    end
    api.shot("list_before")
    api.probe{ addr = 0x02020224, len = 48, tag = "icon_list_before" }
    api.probe{ addr = 0x0600E000 + 19 * 64, len = 20, tag = "bg3_list_before" }
    api.probe{ addr = 0x03004A78, len = 64, tag = "task_list_before" }
    api.probe{ addr = 0x02018000, len = 32, tag = "state_list_before" }

    api.tap("A", 4, 2)
    api.burst("detail", 30, 1)
    api.shot("detail")
    api.probe{ addr = 0x02020224, len = 48, tag = "icon_detail" }
    api.probe{ addr = 0x03004A78, len = 64, tag = "task_detail" }
    api.probe{ addr = 0x02018000, len = 32, tag = "state_detail" }

    api.tap("B", 4, 30)
    api.burst("close", 20, 2)
    api.shot("list_after")
    api.probe{ addr = 0x02020224, len = 48, tag = "icon_list_after" }
    api.probe{ addr = 0x0600E000 + 19 * 64, len = 20, tag = "bg3_list_after" }
    api.probe{ addr = 0x0600F000 + 16 * 64, len = 20, tag = "bg0_row16_after" }

    for i = 1, 3 do
        api.tap("LEFT", 4, 45)
        api.burst(string.format("left%d", i), 10, 6)
    end
    api.shot("info_after")

    for _ = 1, 2 do api.tap("B", 4, 45) end
end

return L.make_scene(L.MENU.POKEMON, "probe_bug44_roundtrip", body)
