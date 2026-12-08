-- ============================================================================
-- _probe_nav_ab_layers.lua — A/B 提示层归属实验
-- 到达地图界面后逐层关 DISPCNT，观察 A/B 条是否消失。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
L.open_menu_at(api, L.MENU.NAV)
api.tap("A", 4, 90)
api.wait(120)
api.tap("A", 4, 90)
api.wait(150)
api.shot("base")

api.poke{ { addr = 0x04000012, width = 2, value = 16 } }  -- BG0VOFS += 16
api.wait(1)
api.shot("bg0_vofs16")

api.poke{ { addr = 0x04000016, width = 2, value = 16 } }  -- BG2VOFS += 16
api.wait(1)
api.shot("bg2_vofs16")

api.poke{ { addr = 0x04000012, width = 2, value = 0 } }   -- restore BG0
api.poke{ { addr = 0x04000016, width = 2, value = 0 } }   -- restore BG2
api.wait(2)
api.shot("restored")

return api.S