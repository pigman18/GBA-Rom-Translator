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

-- ① 先能自由行动（传送术在室内不可用；Route118 户外可）
api.roam{ seq = { "DOWN", "DOWN" }, steps = 8 }
api.shot("mau_boy_pre")

-- ② 跳进 Mauville 城市户外
api.warp{ map = "0:2", x = 29, y = 15, mon = 1 }
api.wait(60)
api.shot("mau_boy_landed")
api.burst("mau_boy_enter_f", 14, 8)

-- ③ boy 在 (29,16) 左右游走；玩家站 (29,15)。轻点 DOWN（仅转身不走进 boy），
--    再连按 A —— boy 游走经过正下方 (29,16) 时即开对话框；逐帧抓拍覆盖逐字打印。
api.tap("DOWN", 2, 10)
api.shot("mau_boy_face")
for i = 1, 24 do
    api.tap("A", 5, 22)
    api.burst(string.format("mau_boy_a%d_f", i), 4, 5)
    api.shot(string.format("mau_boy_a%d", i))
end

-- ④ 若开了框，再逐段推进把两段文本采完整
for i = 1, 6 do
    api.tap("A", 5, 45)
    api.burst(string.format("mau_boy_dlg%d_f", i), 6, 6)
    api.shot(string.format("mau_boy_dlg%d", i))
end
api.tap("B", 4, 30)
api.shot("mau_boy_end")

return api.S
