-- ============================================================================
-- _probe_pcbox_user.lua — 基于「用户存档」(10:5, pos 10,2) 的 PC 盒子场景
--
-- 与 _probe_pcbox_buf2 的差别：
--   · 不 warp：用户存档**本身就站在 Pokémon Center 的电脑前**（10:5 / 10,2），
--     直接按 A 走菜单即可；也避免要求存档里有「传送术」。
--   · 进盒子后同时 dump 面板缓冲（species / 蛋标志 / 昵称源）与截图，
--     用来回答「昵称为什么是日文」—— 需要看的是**实际进面板的字节**，
--     而不是存档里的字节（两条路径可能不同）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("b0_start")

-- 站在电脑前：先拍一张确认画面，再按 A 开电脑菜单
api.shot("b_overworld")
api.tap("A", 6, 50)
api.burst("b_pcmenu_f", 12, 8)
api.shot("b_pcmenu")

api.tap("A", 6, 50)      -- 选「真由美的电脑」
api.shot("b_connect")

api.tap("A", 6, 50)      -- 推掉连接消息
api.shot("b_load")

api.tap("A", 6, 60)      -- 推掉载入消息 → 四项主菜单
api.shot("b_main")

api.tap("A", 6, 60)      -- 第 1 项「取出宝可梦」，队伍满 ⇒ 提示
api.burst("b_partyfull_f", 12, 4)
api.shot("b_partyfull")

api.tap("A", 6, 50)      -- 回主菜单
api.shot("b_back")

api.tap("DOWN", 4, 20)   -- 光标到「寄存宝可梦」
api.shot("b_on_deposit")

api.tap("A", 6, 140)     -- 进盒子
api.burst("b_fade_f", 24, 6)
api.shot("b_box")

-- ★ 面板字节：species(0x02000C20) / 蛋标志(0x02000C29) / 昵称源(0x02000C2A)
--   以及行0 缓冲(0x02000C35)、行1 缓冲(0x02000C59)
api.probe{ addr = 0x02000C20, len = 0x60, tag = "panel_a" }

-- 依次看几只：右键 3 格 + 下移 2 行，每步都拍图 + dump
for i = 1, 3 do
    api.tap("RIGHT", 2, 26)
    api.shot("b_right" .. i)
    api.probe{ addr = 0x02000C20, len = 0x60, tag = "panel_r" .. i }
end
for i = 1, 2 do
    api.tap("DOWN", 2, 26)
    api.shot("b_down" .. i)
    api.probe{ addr = 0x02000C20, len = 0x60, tag = "panel_d" .. i }
end

return api.S
