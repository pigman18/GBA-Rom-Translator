-- ============================================================================
-- _probe_egg_layers.lua — 蛋页左侧紫框「屏上变短」图层定位
--   probe_egg_layers.sav：队伍第 3 格是蛋（slot index 2）。
--   进入蛋摘要页稳定后，逐次 poke DISPCNT 关掉单个 BG 层并截图：
--   哪一层关掉后棕色区域跟着消失/变化，就说明紫框短版是哪一层画的。
--   每关一层后立即恢复 0x1F40。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local Base = 0x1F40

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")
    for _ = 1, 2 do api.tap("DOWN", 4, 30) end
    api.shot("party_sel")
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.shot("party_action_menu")
    api.tap("A", 4, 130)
    api.burst("summary_enter", 30, 4)
    api.shot("egg_stable")

    local function take(label, val)
        api.poke{ { addr = 0x04000000, width = 2, value = val,
                    note = "DISPCNT=" .. string.format("0x%04X", val) .. " " .. label } }
        api.wait(3)
        api.shot(label)
        api.poke{ { addr = 0x04000000, width = 2, value = Base,
                    note = "DISPCNT restore" } }
        api.wait(3)
    end

    take("bg3_off", 0x1740)
    take("bg2_off", 0x1B40)
    take("bg1_off", 0x1D40)
    take("bg0_off", 0x1E40)
    take("all_off", 0x1040)
    api.shot("egg_after")
end

return L.make_scene(L.MENU.POKEMON, "probe_egg_layers", body)