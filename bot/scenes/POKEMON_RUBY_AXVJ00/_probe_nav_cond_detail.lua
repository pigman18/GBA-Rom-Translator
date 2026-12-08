-- ============================================================================
-- _probe_nav_cond_detail.lua — 状态 → 队伍宝可梦 → 详情（雷达图）界面验收
-- 覆盖用户截图「状态详情/雷达图」底部的 A/B 提示。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
L.open_menu_at(api, L.MENU.NAV)
api.tap("A", 4, 90)
api.wait(120)
api.shot("nav_home")

api.tap("DOWN", 4, 20)          -- 状态
api.tap("A", 4, 90)
api.wait(150)
api.shot("cond")

api.tap("A", 4, 90)             -- 队伍宝可梦
api.wait(150)
api.shot("cond_team")

api.tap("A", 4, 90)             -- 详情（雷达图）
api.burst("cond_detail_enter_f", 16, 8)
api.shot("cond_detail")
api.wait(40)
api.shot("cond_detail_settle")

api.tap("START", 4, 60)         -- 尝试打开详情操作菜单
api.burst("cond_menu_enter_f", 16, 8)
api.shot("cond_menu")
api.wait(40)
api.shot("cond_menu_settle")

return api.S