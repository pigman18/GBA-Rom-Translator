-- ============================================================================
-- _probe_nav_map_ab.lua — 领航员地图界面 A/B 提示（双影）探针
--
-- 目的：稳定到达地图界面，为 --gdb-watch 0x0600FC84 等写监视提供固定场景。
-- 存档：nav_full.sav（与 nav_full 场景相同）
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("overworld")

L.open_menu_at(api, L.MENU.NAV)
api.tap("A", 4, 90)
api.wait(120)
api.shot("nav_home")

api.tap("A", 4, 90)
api.wait(120)
api.shot("map_a")
api.wait(30)
api.shot("map_b")

return api.S
