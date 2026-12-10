-- 临时探针：slot0 设灼伤/冰冻，各拍一张摘要页（验证补丁后状态框与图标）
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local PARTY = 0x03004290
local ST = 0x50

local api = L.new()
L.preamble(api)
api.poke({ { addr = PARTY + ST, width = 4, value = 0x10, note = "slot0 brn" } })
L.open_menu_at(api, L.MENU.POKEMON)
api.tap("A", 4, 60)
api.tap("A", 4, 60)
api.tap("A", 4, 160)
api.burst("ps_brn", 8, 8)
api.shot("ps_brn")
api.tap("B", 4, 90)
api.poke({ { addr = PARTY + ST, width = 4, value = 0x20, note = "slot0 frz" } })
api.tap("A", 4, 90)
api.tap("A", 4, 200)
api.burst("ps_frz", 8, 8)
api.shot("ps_frz")
for _ = 1, 3 do api.tap("B", 4, 60) end
return api.S
