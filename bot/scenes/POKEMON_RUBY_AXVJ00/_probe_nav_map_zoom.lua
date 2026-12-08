-- ============================================================================
-- _probe_nav_map_zoom.lua — 地图「按 A 放大」界面验收探针
-- 到达地图界面 → A 放大 → 多帧截图 → B 返回 → 再截。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
L.open_menu_at(api, L.MENU.NAV)
api.tap("A", 4, 90)
api.wait(120)
api.tap("A", 4, 90)
api.wait(150)
api.shot("map")

api.tap("A", 4, 90)     -- 放大
api.burst("zoom_enter_f", 16, 8)
api.shot("zoom")
api.wait(40)
api.shot("zoom_settle")

api.tap("B", 4, 45)     -- 返回常态地图
api.shot("zoom_back")

return api.S
