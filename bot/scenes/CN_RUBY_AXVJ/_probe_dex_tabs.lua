-- _probe_dex_tabs.lua — 图鉴条目页：试 L / R / SELECT / A / RIGHT+A 哪个能切 tab。
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

local DEX_LIST, DEX_ENTRY = 0x9F40, 0x1E40

L.preamble(api)
L.open_menu_at(api, L.MENU.DEX)
api.tap("A", 4, 60)
api.await{ dispcnt = DEX_LIST, timeout = 1500, tag = "list" }
for _ = 1, 3 do api.tap("UP", 4, 20) end
api.wait(30)
api.tap("A", 4, 80)
api.await{ dispcnt = DEX_ENTRY, timeout = 1500, tag = "entry" }
api.wait(60)
api.shot("p_base")

api.tap("L", 4, 60); api.wait(60); api.shot("p_L")
api.tap("R", 4, 60); api.wait(60); api.shot("p_R")
api.tap("SELECT", 4, 60); api.wait(60); api.shot("p_SELECT")
api.tap("RIGHT", 4, 60); api.wait(60); api.shot("p_RIGHT")
api.tap("A", 4, 60); api.wait(120); api.shot("p_RIGHT_A")
api.tap("LEFT", 4, 60); api.wait(60); api.shot("p_LEFT")
api.tap("A", 4, 60); api.wait(120); api.shot("p_LEFT_A")

for _ = 1, 6 do api.tap("B", 4, 60) end
api.wait(120)
api.shot("p_end")
return api.S
