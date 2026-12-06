-- ============================================================================
-- _probe_bug44_layers.lua — 对战技能页「威力/命中」框到底画在哪一层
--   进入摘要「对战技能」页并打开详情后，逐次关 DISPCNT 的 BG0/1/2/3/OBJ，
--   哪一层关掉后左侧框/底消失，就说明它属于哪一层。
--   默认存档：bug39_oddish_name_v2.sav（或 --save 用户副本）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local Base = 0x1F40

local function body(api)
    api.burst("party_enter", 10, 6)
    api.shot("party_list")
    api.tap("A", 4, 60)
    api.burst("party_action", 8, 6)
    api.tap("A", 4, 130)
    api.burst("summary_enter", 10, 8)
    for i = 1, 2 do
        api.tap("RIGHT", 4, 45)
        api.burst(string.format("tab_right%d", i), 10, 6)
    end
    api.tap("A", 4, 2)
    api.burst("move_detail", 30, 1)
    api.shot("detail_base")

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
    api.shot("after")

    for _ = 1, 3 do api.tap("B", 4, 45) end
end

return L.make_scene(L.MENU.POKEMON, "probe_bug44_layers", body)