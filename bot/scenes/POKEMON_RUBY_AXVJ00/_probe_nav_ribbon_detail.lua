-- ============================================================================
-- _probe_nav_ribbon_detail.lua — 纪念奖章：第一只 → A 放大 → RIGHT 切换
-- 用户 2026-12-08 补充 BUG：按 RIGHT 后右侧奖章不变大、底部出现黑色图标。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
L.open_menu_at(api, L.MENU.NAV)
api.tap("A", 4, 90)
api.wait(120)
api.shot("nav_home")

for _ = 1, 3 do api.tap("DOWN", 4, 20) end   -- 丰缘地图→状态→训练家之眼→纪念奖章
api.shot("nav_on_ribbon")
api.tap("A", 4, 90)
api.wait(150)
api.shot("ribbon_list")

api.tap("A", 4, 90)          -- 第一只宝可梦详情
api.wait(150)
api.shot("ribbon_detail")

api.tap("A", 4, 90)          -- 按 A：奖章放大
api.wait(100)
api.shot("ribbon_big")

api.tap("RIGHT", 4, 90)      -- 按右：应该切到右边奖章
api.wait(100)
api.shot("ribbon_right")

api.tap("RIGHT", 4, 90)
api.wait(100)
api.shot("ribbon_right2")

api.tap("LEFT", 4, 90)
api.wait(100)
api.shot("ribbon_left")

api.tap("B", 4, 45)
api.shot("ribbon_back")

return api.S