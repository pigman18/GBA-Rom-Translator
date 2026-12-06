-- ============================================================================
-- _probe_bug44_roundtrip_healthy.lua — BUG-44：无状态（健康）怪详情往返
--   与 _probe_bug44_roundtrip 相同，但先 DOWN 1 选蘑蘑菇（Lv18，无异常状态，
--   没有状态小框）。验证详情关掉后 BG3 row19 保持棕色、不会凭空出现白胶囊。
--   默认存档：bug39_oddish_name_v2.sav。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.tap("DOWN", 4, 26)          -- 选蘑蘑菇（bug42 同款路径）
    api.shot("healthy_selected")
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
    api.probe{ addr = 0x0600E000 + 18 * 64, len = 40, tag = "bg3_rows18_19_before" }

    api.tap("A", 4, 2)
    api.burst("detail", 30, 1)
    api.shot("detail")
    api.probe{ addr = 0x0600E000 + 18 * 64, len = 40, tag = "bg3_rows18_19_detail" }

    api.tap("B", 4, 30)
    api.burst("close", 20, 2)
    api.shot("list_after")
    api.probe{ addr = 0x0600E000 + 18 * 64, len = 40, tag = "bg3_rows18_19_after" }

    for i = 1, 3 do
        api.tap("LEFT", 4, 45)
        api.burst(string.format("left%d", i), 10, 6)
    end
    api.shot("info_after")

    for _ = 1, 2 do api.tap("B", 4, 45) end
end

return L.make_scene(L.MENU.POKEMON, "probe_bug44_roundtrip_healthy", body)
