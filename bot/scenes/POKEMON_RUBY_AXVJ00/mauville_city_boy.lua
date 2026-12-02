-- ============================================================================
-- mauville_city_boy.lua — 紫堇市(Mauville)城市户外，商店门口右边的男孩NPC
--
-- NPC 依据：tools/pokeruby/data/maps/MauvilleCity/map.json
--   object_event 0 = OBJ_EVENT_GFX_BOY_3 @ (29,16)  MOVEMENT_TYPE_WANDER_LEFT_AND_RIGHT
--   script = MauvilleCity_EventScript_Boy → msgbox MauvilleCity_Text_NurseHurtMonBackToHealth
--   （= 用户截图那句「进行宝可梦对战固然不错…但如果自己的宝可梦在对战中受伤了，一定要温柔地照顾它们才行」）
-- 地图：group 0 map 2 = "0:2"（map_groups.json）；Mart 门 warp 在 (23,14)，该 boy 在其右下街道。
--
-- 到达：Route118 户外存档 + 传送术 warp 到 (29,15)（boy 正上方，city 街道应可走）。
-- 该 NPC 左右游走，故面朝下后多次按 A 捕捉，并逐帧连拍覆盖逐字打印与换段重绘。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("mau_boy_start")

-- ① 直接 warp（不要在 Route118 草丛里走动，会触发野生遇敌）
api.shot("mau_boy_pre")

-- ② 跳进 Mauville 城市户外（落在商店前街道 row16 左侧）
api.warp{ map = "0:2", x = 24, y = 16, mon = 1 }
api.wait(60)
api.shot("mau_boy_landed")
api.burst("mau_boy_enter_f", 14, 8)

-- ③ 沿 row16 向右走，撞到 boy 停下（顶住 NPC），再按 A 触发对话。
api.roam{ seq = { "RIGHT" }, steps = 12 }
for i = 1, 4 do api.tap("RIGHT", 5, 14) end
api.shot("mau_boy_bump")
for i = 1, 12 do
    api.tap("A", 5, 24)
    api.burst(string.format("mau_boy_a%d_f", i), 4, 5)
    api.shot(string.format("mau_boy_a%d", i))
end

-- ④ 逐段推进，把三段文本采完整
for i = 1, 8 do
    api.tap("A", 5, 45)
    api.burst(string.format("mau_boy_dlg%d_f", i), 6, 6)
    api.shot(string.format("mau_boy_dlg%d", i))
end
api.tap("B", 4, 30)
api.shot("mau_boy_end")

return api.S
