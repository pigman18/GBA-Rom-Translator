-- ============================================================================
-- _probe_nav_search_detail_5char.lua — 查找 → 帅气 → 列表滚到五字名 → 详情
-- 存档：bug39_oddish_name_v2.sav（用户主存档 7944cfdb…）
-- 默认下滚 137 格（多刺菊石兽）；B 回列表后再上/下各看一个相邻条目。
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
api.tap("A", 4, 90)             -- 帅气（第一项）
api.burst("search_list_enter_f", 16, 8)
api.wait(40)

local N = tonumber(os.getenv("BOT_DETAIL_DOWN") or "137")
for _ = 1, N do
    api.tap("DOWN", 4, 20)
end
api.shot("search_list_deep")

api.tap("A", 4, 90)             -- 详情（五字名）
api.burst("detail_5char_enter_f", 16, 8)
api.wait(40)
api.shot("detail_5char")
api.wait(40)
api.shot("detail_5char_settle")

api.tap("B", 4, 45)             -- 回列表，看上一个（三字名）
api.shot("list_back")
api.tap("UP", 4, 20)
api.shot("list_up")
api.tap("A", 4, 90)
api.burst("detail_short_enter_f", 16, 8)
api.wait(40)
api.shot("detail_short")
api.wait(40)
api.shot("detail_short_settle")

return api.S
