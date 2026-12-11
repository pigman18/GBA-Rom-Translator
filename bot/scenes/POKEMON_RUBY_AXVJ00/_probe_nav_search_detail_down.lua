-- ============================================================================
-- _probe_nav_search_detail_down.lua — 详情页内连续 DOWN 切换，找残字/白框
-- 存档：bug39_oddish_name_v2.sav（用户主存档）
-- BOT_DETAIL_DOWN 控制按 DOWN 次数，默认 40。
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
api.wait(60)
api.tap("A", 4, 90)             -- 详情（第 1 条）
api.burst("detail0_enter_f", 16, 8)
api.wait(40)
api.shot("detail_down000")

local N = tonumber(os.getenv("BOT_DETAIL_DOWN") or "40")
for i = 1, N do
    api.tap("DOWN", 4, 60)
    api.shot(string.format("detail_down%03d", i))
end

return api.S
