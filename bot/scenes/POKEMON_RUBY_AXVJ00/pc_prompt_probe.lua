-- ============================================================================
-- pc_storage.lua — 宝可梦中心 PC 存宠/换宠（取出/寄存）
--
-- 【目标】复现两处「译文比原文短→窗口尾部残留」通用算法 BUG：
--   ① 点「真由美的电脑」后打印「连上了真由美的电脑!」右上角小乱码（尾部残留）
--   ② 队伍满时选「取出宝可梦」提示文案比原文短 → 残留旧字
--
-- 【到达】warp 到 Mauville 宝可梦中心 1F（map=10:5），落点 (7,8)。
--   中心 1F 布局 14×9，PC 在 (10,1)（metatile 4 / MB_PC=0x83）。
--   走到 (10,2) 面朝 UP 按 A 打开 PC 菜单（真由美的电脑/1ゴイ的电脑/关闭电源）。
--   warp 需传送术，室内不可用 → 存档用 Route118（野外、带传送术）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("pc_start")

-- ② 跳进 Mauville 宝可梦中心 1F（存档 pc_warp.sav 的 mon1 已改为传送术 100）
api.warp{ map = "10:5", x = 7, y = 8, mon = 1 }
api.wait(150)
api.burst("pc_inside_f", 14, 8)
api.shot("pc_inside")

-- ③ 走到 PC(10,1) 前的 (10,2)：列 x=10 自 y8 至 y2 全可走
api.roam{ seq = { "RIGHT" }, steps = 3 }
api.shot("pc_r3")
api.roam{ seq = { "UP" }, steps = 6 }
api.shot("pc_u6")
api.tap("UP", 2, 10)          -- 面朝 UP（PC 在 (10,1)，被挡不会移动）
api.tap("A", 6, 50)
api.burst("pc_menu_f", 12, 8)
api.shot("pc_menu")           -- 期望：真由美的电脑 / 1ゴイ的电脑 / 关闭电源

-- ④ 选「真由美的电脑」(第1项) → 连接消息（BUG① 目标帧）
-- 探针版：把 18 帧拆成 3 段，每段都落 RAM/VRAM，抓「提示刚打印」那一帧
api.tap("A", 6, 30)
api.burst("probe_f1", 8, 6)
api.shot("probe_t1")
api.burst("probe_f2", 8, 6)
api.shot("probe_t2")
api.burst("probe_f3", 14, 6)
api.shot("probe_t3")
api.shot("pc_connect")

-- ⑤ 进入取出/寄存系统（调出了宝可梦寄放系统!）→ 主菜单
api.burst("pc_storage_enter_f", 16, 6)
api.shot("pc_storage_enter")
-- 选「取出宝可梦」(第1项) → 队伍满时提示（BUG② 目标帧）
api.tap("A", 6, 50)
api.burst("pc_withdraw_f", 16, 6)
api.shot("pc_withdraw")       -- 期望：同行宝可梦已满提示 + 残留
-- 多推几帧覆盖逐字打印与残留定型
for i = 1, 4 do
    api.tap("A", 5, 30)
    api.burst(string.format("pc_withdraw%d_f", i), 10, 6)
    api.shot(string.format("pc_withdraw%d", i))
end

return api.S
