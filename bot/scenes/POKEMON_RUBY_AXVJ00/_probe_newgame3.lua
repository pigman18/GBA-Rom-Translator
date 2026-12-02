-- ============================================================================
-- _probe_newgame3.lua — 新游戏流程探针 3：长等待稳定步进
--
-- 前两轮教训（2026-12-03）：
--   · wait 25/30 帧太短：A 会按在逐字打印中间被吞，步数漂移 2 步以上
--   · 性别选择 / 名字列表 / 对话三者 DISPCNT 同为 0x1340，无法用 await 区分
--   · 起名输入界面 = DISPCNT 0x1F40 / BG0 0x1F00（可区分）
-- 本探针把每次 A 的等待拉长到 70 帧，逐步截图，用「步数→画面」建立稳定映射。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

api.await{ dispcnt = 0x1741, bg0 = 0x180B, timeout = 8000, tag = "title" }
api.shot("title")
api.tap("A", 20, 50)
api.await{ dispcnt = 0x3140, bg0 = 0x1F08, timeout = 8000, tag = "mainmenu" }
api.shot("mainmenu")
api.tap("A", 20, 90)
api.shot("enter_new")

for i = 1, 30 do
    api.tap("A", 10, 70)
    api.shot(string.format("a%02d", i))
end

return api.S
