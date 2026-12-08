-- ============================================================================
-- _probe_party_layers.lua — 队伍界面五字名被裁：名字到底画在哪个图层
--   probe_party_layers.sav：队伍第 5 只是「梦歌仙人掌」（五字，右列最后一行）。
--   进入队伍界面稳定后，逐次 poke DISPCNT 关掉单个 BG/OBJ 层并截图：
--   哪一层关掉后名字消失，就说明名字由哪一层绘制。
--   每关一层后立即恢复 0x1F40。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local Base = 0x1F40

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")

    local function take(label, val)
        api.poke{ { addr = 0x04000000, width = 2, value = val,
                    note = "DISPCNT=" .. string.format("0x%04X", val) .. " " .. label } }
        api.wait(3)
        api.shot(label)
        api.poke{ { addr = 0x04000000, width = 2, value = Base,
                    note = "DISPCNT restore" } }
        api.wait(3)
    end

    take("obj_off", 0x0F40)
    take("bg0_off", 0x1E40)
    take("bg1_off", 0x1D40)
    take("bg2_off", 0x1B40)
    take("bg3_off", 0x1740)
    api.shot("party_after")
end

return L.make_scene(L.MENU.POKEMON, "probe_party_layers", body)
