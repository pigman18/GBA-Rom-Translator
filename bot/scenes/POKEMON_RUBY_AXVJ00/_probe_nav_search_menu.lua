-- ============================================================================
-- _probe_nav_search_menu.lua — 状态→查找→帅气→详情→确认面板（けってい/やめる）
-- 用户 2026-12-08 指出的界面：六围图详情页按 A 打开确认面板。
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
api.wait(150)
api.shot("search_list")

api.tap("A", 4, 90)             -- 第一只宝可梦详情（六围图）
api.wait(150)
api.shot("search_detail")

api.tap("A", 4, 90)             -- 确认面板（けってい/やめる）
api.burst("search_menu_enter_f", 16, 8)
api.shot("search_menu")
api.wait(40)
api.shot("search_menu_settle")

return api.S