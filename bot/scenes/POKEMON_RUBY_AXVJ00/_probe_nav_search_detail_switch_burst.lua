-- ============================================================================
-- _probe_nav_search_detail_switch_burst.lua — 详情页切换连拍（找切换瞬态白框）
-- 存档：bug39_oddish_name_v2.sav；默认在第 27 次 DOWN（穿山鼠→穿山王）连拍。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
L.open_menu_at(api, L.MENU.NAV)
api.tap("A", 4, 90)
api.wait(120)
api.tap("DOWN", 4, 20)
api.tap("A", 4, 90)
api.wait(150)
api.tap("DOWN", 4, 20)
api.tap("A", 4, 90)
api.wait(150)
api.tap("A", 4, 90)             -- 帅气
api.wait(60)
api.tap("A", 4, 90)             -- 详情
api.wait(120)

local N = tonumber(os.getenv("BOT_BURST_AT") or "27")
for i = 1, N - 1 do
    api.tap("DOWN", 4, 20)
end
api.shot("before_switch")
api.tap("DOWN", 4, 2)
api.burst("switch_burst_f", 24, 4)
api.wait(40)
api.shot("after_switch")

return api.S
