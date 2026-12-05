-- probe_boot.lua — 美版汉化启动探针：看自带 .sav 能读到哪、菜单长什么样。
-- 不比较、不验收，只按时间轴连拍；每张 shot 会 dump vram/pal/io/oam/ram。
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

for i = 1, 8 do
    api.wait(600)
    api.shot(string.format("boot_t%02d", i))
end

-- 在最后一张之后按 A 若干次，看是否进「继续游戏」/是否已读档
api.tap("A", 20, 90)
api.wait(300)
api.shot("boot_afterA1")
api.tap("A", 20, 90)
api.wait(300)
api.shot("boot_afterA2")
api.wait(600)
api.shot("boot_afterA2b")

return api.S
