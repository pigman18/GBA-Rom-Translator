-- probe_menu.lua — 读档后把开始菜单逐项拍下来，确认美版汉化的菜单顺序/项数。
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.boot_and_load(api)
api.wait(300)
api.shot("ow")

api.tap("START", 4, 60)
api.wait(60)
api.shot("menu_00")
for i = 1, 9 do
    api.tap("DOWN", 4, 14)
    api.wait(12)
    api.shot(string.format("menu_%02d", i))
end
api.tap("B", 4, 40)
api.wait(40)
api.shot("ow_after")

return api.S
