-- ============================================================================
-- pc_box.lua — PC 寄存宝可梦的「盒子」界面
--
-- 【到达】经 _probe_pcbox_a 逐帧取证确认的真实按键链（一句消息一次 A）：
--   选电脑菜单 → A → 「连上了真由美的电脑!」→ A → 「调出了宝可梦寄放系统!」
--   → A → 四项主菜单（取出/寄存/整理盒子/再见，光标默认第 1 项）
--   → A → 队伍满 ⇒ 「同行宝可梦已满」(Task case 3)
--   → A → 回主菜单(Task case 2) → DOWN → 「寄存宝可梦」
--   → A → 队伍>1 ⇒ FadeScreen 进盒子
--
-- 画面证据：work/.../_probe_pcbox_a/20261203T120136_786288
--   110 选电脑菜单 / 112 连上了 / 190 调出了 / 250 四项主菜单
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
api.tap("UP", 2, 10)          -- 面朝 PC
api.tap("A", 6, 50)           -- 打开 PC
api.burst("b_pcmenu_f", 12, 8)
api.shot("b_pcmenu")          -- 期望：真由美的电脑 / 祐树的电脑 / 关闭电源

api.tap("A", 6, 50)           -- 选真由美的电脑
api.shot("b_connect")         -- 期望：连上了真由美的电脑!

api.tap("A", 6, 50)           -- 推掉连接消息
api.shot("b_load")            -- 期望：调出了宝可梦寄放系统!

api.tap("A", 6, 60)           -- 推掉载入消息 → 四项主菜单
api.shot("b_main")            -- 期望：取出宝可梦 / 寄存宝可梦 / 整理盒子 / 再见

api.tap("A", 6, 60)           -- 选第 1 项「取出宝可梦」，队伍满 ⇒ 提示
api.burst("b_partyfull_f", 12, 4)
api.shot("b_partyfull")       -- 期望：同行宝可梦已满

api.tap("A", 6, 50)           -- 提示后回主菜单
api.shot("b_back")

api.tap("DOWN", 4, 20)        -- 光标移到「寄存宝可梦」
api.shot("b_on_deposit")

api.tap("A", 6, 140)          -- 队伍 6 只 ⇒ 淡出进盒子
api.burst("b_fade_f", 24, 6)
api.shot("b_box")             -- 期望：盒子界面（左面板 ポケモンデータ）

-- 盒子内移动光标，刷新左侧面板的宝可梦
for i = 1, 3 do
    api.tap("RIGHT", 2, 26)
    api.shot(string.format("b_right%d", i))
end
for i = 1, 2 do
    api.tap("DOWN", 2, 26)
    api.shot(string.format("b_down%d", i))
end

return api.S
