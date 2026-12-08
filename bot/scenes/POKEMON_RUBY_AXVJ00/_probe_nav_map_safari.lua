-- ============================================================================
-- _probe_nav_map_safari.lua — 地图放大视图 → 逐格移动到 121 号道路/Safari Zone
-- 用户 2026-12-08 报：放大视图右侧地名列表第二行「サファリゾーン_リ_5」未翻译。
-- 该列表 = 当前扇区名 + GetLandmarkName 地标名（121 号道路后打印「狩猎地带」）。
-- 单方向逐格移动，每步等 240 帧（15 格动画）后再截图。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
L.open_menu_at(api, L.MENU.NAV)
api.tap("A", 4, 90)         -- 丰缘地图
api.wait(180)
api.tap("A", 4, 90)         -- 进入地图
api.wait(180)
api.tap("A", 4, 90)         -- 放大视图
api.wait(180)
api.shot("zoom_start")

for i = 1, 3 do
    api.tap("LEFT", 4, 12)
    api.wait(240)
    api.shot(string.format("left_%02d", i))
end
for i = 1, 3 do
    api.tap("UP", 4, 12)
    api.wait(240)
    api.shot(string.format("up_%02d", i))
end

return api.S
