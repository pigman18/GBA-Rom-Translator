-- ============================================================================
-- _probe_bug44_map.lua — BUG-44：对战技能页 BG1 威力/命中框 map 现状
--   信息页 → probe 页号/BG1 map；切到对战技能页 → 再 probe。
--   extend_moves_box_bg1 是否执行，看 row13 col0/col1 是否变成
--   col0=edge, col1=inner（幂等标记：原来 col1==0x302E）。
--   用法：--save _probe_bug44_user.sav
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local function body(api)
    api.burst("party_enter", 10, 6)
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)

    api.probe{ addr = 0x02018000, len = 16, tag = "page_info" }
    api.probe{ addr = 0x03004A78, len = 16, tag = "task_record_info" }
    api.probe{ addr = 0x0202322C, len = 40, tag = "species_buf_info" }
    api.probe{ addr = 0x0600F000 + 14 * 64, len = 24, tag = "bg0_row14_info" }
    api.probe{ addr = 0x0600F000 + 15 * 64, len = 24, tag = "bg0_row15_info" }
    api.probe{ addr = 0x02020004, len = 48, tag = "gsprites0_info" }
    api.probe{ addr = 0x06005800 + 13 * 64, len = 256, tag = "bg1_info_rows13_16" }

    for i = 2, 3 do
        api.tap("RIGHT", 4, 45)
        api.burst(string.format("tab%d", i), 10, 6)
    end
    api.wait(20)
    api.probe{ addr = 0x02018000, len = 16, tag = "page_moves" }
    api.probe{ addr = 0x06005800 + 13 * 64, len = 256, tag = "bg1_moves_rows13_16" }
    api.probe{ addr = 0x06005800 + 17 * 64, len = 128, tag = "bg1_moves_rows17_18" }

    api.tap("A", 4, 2)
    api.burst("move_detail", 30, 1)
    api.wait(10)
    api.probe{ addr = 0x02018000, len = 16, tag = "page_detail" }
    api.probe{ addr = 0x03004A78, len = 16, tag = "task_record" }
    api.probe{ addr = 0x02020004, len = 48, tag = "gsprites0_detail" }
    api.scan{ addr = 0x02020004, len = 0x1144, value = 0x083975C8, width = 4,
              tag = "find_status_icon" }
    api.probe{ addr = 0x02020224, len = 48, tag = "icon_struct_detail" }
    api.probe{ addr = 0x06005800 + 13 * 64, len = 256, tag = "bg1_detail_rows13_16" }
    api.probe{ addr = 0x06005800 + 17 * 64, len = 128, tag = "bg1_detail_rows17_18" }
    api.probe{ addr = 0x0600E000 + 19 * 64, len = 32, tag = "bg3_row19" }
    api.probe{ addr = 0x02021DA0, len = 4, tag = "icon_sprite_id" }

    for _ = 1, 3 do api.tap("B", 4, 45) end
end

return L.make_scene(L.MENU.POKEMON, "probe_bug44_map", body)
