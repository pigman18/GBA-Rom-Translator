-- mauville_maniac.lua — Mauville(0:2) 疯狂男(MANIAC @14,11, FACE_RIGHT) 对话对照
-- 目的：与同模板的 boy 对话对比，判断 BUG-21 是否为「某条消息内容」触发。
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()
L.preamble(api)
api.shot("mau_man_start")
api.warp{ map = "0:2", x = 14, y = 12, mon = 1 }
api.wait(60)
api.shot("mau_man_landed")
api.burst("mau_man_enter_f", 12, 8)
api.tap("UP", 3, 12)
for i = 1, 10 do
    api.tap("A", 5, 24)
    api.burst(string.format("mau_man_a%d_f", i), 4, 5)
    api.shot(string.format("mau_man_a%d", i))
end
for i = 1, 8 do
    api.tap("A", 5, 45)
    api.burst(string.format("mau_man_dlg%d_f", i), 6, 6)
    api.shot(string.format("mau_man_dlg%d", i))
end
api.tap("B", 4, 30)
api.shot("mau_man_end")
return api.S
