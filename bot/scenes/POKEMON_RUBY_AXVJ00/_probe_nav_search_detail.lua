-- ============================================================================
-- _probe_nav_search_detail.lua — 查找 → 帅气 → 结果列表 → 宝可梦详情（第一行布局）
-- 存档：bug39_oddish_name_v2.sav（用户主存档 7944cfdb…，含五字名 梦歌仙人掌）
-- 用途：复现/验收领航员查找详情页第一行「名字 + 性别 + Lv + 数字」的排版。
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

-- 前 4 行逐个进入详情再返回，覆盖不同长度名字
for i = 1, 4 do
    api.tap("A", 4, 90)
    api.burst(string.format("search_detail%d_enter_f", i), 16, 8)
    api.wait(40)
    api.shot(string.format("search_detail%d", i))
    api.wait(40)
    api.shot(string.format("search_detail%d_settle", i))
    api.tap("B", 4, 45)
    api.shot(string.format("search_list_back%d", i))
    api.tap("DOWN", 4, 20)
    api.shot(string.format("search_list_down%d", i))
end

return api.S
