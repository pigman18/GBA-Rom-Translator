-- ============================================================================
-- _probe_nav_search_menu.lua — 状态→查找→帅气→列表→详情→确认面板
-- 存档：probe_nav_search_menu.sav = 主存档副本（SHA 566fa985…）。
-- 用户 2026-12-08 指出的界面：列表名字后的 8px 性别/等级与 12px 中文名布局；
-- 详情页按 A 打开确认面板。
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

-- 列表滚动：下 30 格 + 上 30 格，逐格截图。
-- 主存档列表含妙蛙/小火龙/杰尼龟/水箭龟/绿毛虫/铁甲蛹；BUG-49 复现段在
-- 水箭龟 → 绿毛虫附近（继续下移时名字乱码）。
for i = 1, 30 do
    api.tap("DOWN", 4, 20)
    api.shot(string.format("search_down%02d", i))
end
api.shot("search_list_bottom")
for i = 1, 30 do
    api.tap("UP", 4, 20)
    api.shot(string.format("search_up%02d", i))
end

api.tap("A", 4, 90)             -- 第一只宝可梦详情（六围图）
api.burst("search_detail_enter_f", 16, 8)
api.wait(40)
api.shot("search_detail")

api.tap("A", 4, 90)             -- 确认面板（けってい/やめる）
api.burst("search_menu_enter_f", 16, 8)
api.shot("search_menu")
api.wait(40)
api.shot("search_menu_settle")

return api.S