-- ============================================================================
-- _probe_nav_search_5char.lua — 查找列表五字种族名复现（BUG-50）
-- 存档：show_boxes386.sav（386 只）。路径同 _probe_nav_search_menu：
-- 状态→查找→帅气→列表，向下滚动 120 格，逐格截图；只做列表段。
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
api.shot("cond")

api.tap("DOWN", 4, 20)          -- 查找
api.tap("A", 4, 90)
api.wait(150)
api.shot("cond_search")

api.tap("A", 4, 90)             -- 帅气（第一项）
api.burst("search_list_enter_f", 16, 8)
api.wait(40)
api.shot("search_list")

local N = tonumber(os.getenv("BOT_5CHAR_DOWN") or "400")
for i = 1, N do
    api.tap("DOWN", 4, 20)
    api.shot(string.format("search_down%03d", i))
end
api.shot("search_list_bottom")

return api.S
