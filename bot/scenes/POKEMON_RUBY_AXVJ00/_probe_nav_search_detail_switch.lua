-- ============================================================================
-- _probe_nav_search_detail_switch.lua — 在详情页内用方向键切换条目
-- 目的：复现「不返回列表、直接切换」时的第二行残字与右上角白框。
-- 存档：bug39_oddish_name_v2.sav（用户主存档）
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
L.open_menu_at(api, L.MENU.NAV)
api.tap("A", 4, 90)
api.wait(120)

api.tap("DOWN", 4, 20)          -- 状态
api.tap("A", 4, 90)
api.wait(150)
api.tap("DOWN", 4, 20)          -- 查找
api.tap("A", 4, 90)
api.wait(150)
api.tap("A", 4, 90)             -- 帅气
api.burst("list_enter_f", 16, 8)
api.wait(40)
api.shot("list")

api.tap("A", 4, 90)             -- 详情（第 1 条）
api.burst("detail_enter_f", 16, 8)
api.wait(40)
api.shot("detail0")
api.wait(40)
api.shot("detail0_settle")

for i = 1, 4 do
    api.tap("RIGHT", 4, 60)
    api.shot(string.format("detail_right%d", i))
end
for i = 1, 4 do
    api.tap("LEFT", 4, 60)
    api.shot(string.format("detail_left%d", i))
end
for i = 1, 2 do
    api.tap("DOWN", 4, 60)
    api.shot(string.format("detail_down%d", i))
end
for i = 1, 3 do
    api.tap("UP", 4, 60)
    api.shot(string.format("detail_up%d", i))
end

return api.S
