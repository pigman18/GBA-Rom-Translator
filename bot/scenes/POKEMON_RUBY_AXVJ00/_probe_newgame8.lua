-- ============================================================================
-- _probe_newgame8.lua — 新游戏探针 8：卡车/开场过场用长等待推进
-- 探针 7 发现：名字确认后进入卡车（DISPCNT 恒 0x7F60），连续 A 到「搬家公司」
-- 对话框后画面不再变化 —— 说明此时是过场（动画/等待），不是对话翻页。
-- 本探针把推进改成「wait 300 + A」，看开场何时解锁。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

api.await{ dispcnt = 0x1741, bg0 = 0x180B, timeout = 8000, tag = "title" }
api.tap("A", 20, 50)
api.await{ dispcnt = 0x3140, bg0 = 0x1F08, timeout = 8000, tag = "mainmenu" }
api.tap("A", 20, 90)

for i = 1, 16 do
    api.tap("A", 10, 70)
    api.shot(string.format("a%02d", i))
end
api.tap("A", 20, 90)
api.tap("DOWN", 20, 40)
api.tap("A", 20, 90)
api.tap("A", 20, 60)
api.shot("named")

for i = 1, 16 do
    api.wait(240)
    api.tap("A", 10, 60)
    api.shot(string.format("w%02d", i))
end

-- 试 START（若此时已解锁菜单）
api.tap("START", 20, 90)
api.shot("menu_try")

return api.S
