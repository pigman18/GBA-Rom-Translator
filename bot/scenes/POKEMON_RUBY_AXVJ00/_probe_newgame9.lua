-- ============================================================================
-- _probe_newgame9.lua — 新游戏探针 9：菜单内「保存」操作验证
-- 探针 8 结论：卡车内部 START 菜单可用，选项为「背包 / 祐↑ / 保存 / 设置 / 退出」。
-- 本探针验证：DOWN×2 → A 保存 → 确认 → 完成，并观察每一步的弹窗形态。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

api.await{ dispcnt = 0x1741, bg0 = 0x180B, timeout = 8000, tag = "title" }
api.tap("A", 20, 50)
api.await{ dispcnt = 0x3140, bg0 = 0x1F08, timeout = 8000, tag = "mainmenu" }
api.tap("A", 20, 90)

for i = 1, 16 do
    api.tap("A", 10, 70)
    api.shot(string.format("a%02d", i))
end
api.tap("A", 20, 90)
api.shot("name_list_m")
api.tap("DOWN", 20, 40)
api.shot("name_sel_m")
api.tap("A", 20, 90)
api.shot("name_confirm_m")
api.tap("A", 20, 60)
api.shot("named")

for i = 1, 16 do
    api.wait(240)
    api.tap("A", 10, 60)
end
api.tap("START", 20, 90)
api.shot("menu_open")

api.tap("DOWN", 20, 50)
api.shot("menu_m1")
api.tap("DOWN", 20, 50)
api.shot("menu_m2")

api.tap("A", 20, 100)
api.shot("save_prompt")
api.tap("A", 20, 100)
api.shot("save_after1")
api.tap("A", 20, 100)
api.shot("save_after2")
api.tap("A", 20, 100)
api.shot("save_after3")

return api.S
