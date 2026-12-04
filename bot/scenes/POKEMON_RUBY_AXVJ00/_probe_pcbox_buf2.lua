-- ============================================================================
-- _probe_pcbox_buf2.lua — 直接复用 pc_box 的已验证按键链，进盒子后 dump 三行缓冲
-- 目的：查第二行「种族名」为什么从 x16 起（昵称行是 x8）
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("b0_start")

api.warp{ map = "10:5", x = 7, y = 8, mon = 1 }
api.wait(150)
api.burst("b_inside_f", 14, 8)

api.roam{ seq = { "RIGHT" }, steps = 3 }
api.roam{ seq = { "UP" }, steps = 6 }
api.tap("UP", 2, 10)
api.tap("A", 6, 50)
api.burst("b_pcmenu_f", 12, 8)
api.shot("b_pcmenu")

api.tap("A", 6, 50)
api.shot("b_connect")

api.tap("A", 6, 50)
api.shot("b_load")

api.tap("A", 6, 60)
api.shot("b_main")

api.tap("A", 6, 60)
api.burst("b_partyfull_f", 12, 4)
api.shot("b_partyfull")

api.tap("A", 6, 50)
api.shot("b_back")

api.tap("DOWN", 4, 20)
api.shot("b_on_deposit")

api.tap("A", 6, 140)
api.burst("b_fade_f", 24, 6)
api.shot("b_box")

-- ★ 进盒子后立刻 dump 左面板缓冲（三行文字 + 名字/等级）
api.probe{ addr = 0x02000C20, len = 0x60, tag = "row_buf_a" }
api.probe{ addr = 0x02000C00, len = 0x60, tag = "row_buf_pre" }

for i = 1, 2 do
    api.tap("RIGHT", 2, 26)
    api.probe{ addr = 0x02000C20, len = 0x60, tag = "row_buf_r" .. i }
end
for i = 1, 1 do
    api.tap("DOWN", 2, 26)
    api.probe{ addr = 0x02000C20, len = 0x60, tag = "row_buf_d" .. i }
end

return api.S
