-- ============================================================================
-- nav_full.lua — 领航员（ポケナビ）全部操作
--
-- 【到达目标】野外 → START → 「领航员」→ A → 主菜单
--   1. 主菜单 5 项逐项下移（每项高亮 + 底部说明）
--   2. 第 1 项 丰缘地图：进入、方向键移动、返回
--   3. 第 2 项 状态：进入、左右翻页、返回
--   4. 第 3 项 训练家之眼：进入、列表上下、详情、L/R、返回
--   5. 第 4 项 纪念奖章：进入、列表下移、返回
--   6. 第 5 项 关闭：执行关闭回野外
--   7. 再开一次，确认可重复进入
--
-- 【存档】nav_full.sav（RoCs-PC Ruby 完美存档，SHA 962b6cef…）
-- 【观察点】每个子界面进入/操作/返回都要有帧；动画用 burst 连帧。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("overworld")

-- ── 打开领航员 ────────────────────────────────────────────────────────────
L.open_menu_at(api, L.MENU.NAV)
api.shot("nav_menu_on_item")
api.tap("A", 4, 90)
api.burst("nav_boot_f", 20, 8)
api.shot("nav_boot")
api.wait(60)
api.shot("nav_home")

-- ── 主菜单 5 项 ──────────────────────────────────────────────────────────
for i = 2, 5 do
    api.tap("DOWN", 4, 30)
    api.burst(string.format("nav_item%d_f", i), 6, 6)
    api.shot(string.format("nav_item%d", i))
end
for _ = 1, 4 do api.tap("UP", 4, 10) end
api.wait(20)
api.shot("nav_back_top")

-- ── 1. 丰缘地图 ──────────────────────────────────────────────────────────
api.tap("A", 4, 90)
api.burst("map_enter_f", 16, 8)
api.shot("map_enter")
api.wait(40)
api.shot("map_settle")
for _, k in ipairs({"UP", "DOWN", "LEFT", "RIGHT"}) do
    api.tap(k, 4, 20)
    api.shot("map_" .. k)
end
api.tap("B", 4, 45)
api.burst("map_back_f", 10, 6)
api.shot("map_back")

-- ── 2. 状态（コンディション）─────────────────────────────────────────────
api.tap("DOWN", 4, 20)
api.shot("nav_on_condition")
api.tap("A", 4, 90)
api.burst("cond_enter_f", 16, 8)
api.shot("cond_enter")
api.wait(40)
api.shot("cond_settle")
for i = 1, 3 do
    api.tap("RIGHT", 4, 20)
    api.shot(string.format("cond_right%d", i))
end
for i = 1, 3 do
    api.tap("LEFT", 4, 20)
    api.shot(string.format("cond_left%d", i))
end
-- 状态 → 队伍宝可梦详情（左侧「てもちポケモン」标签）
api.tap("A", 4, 90)
api.burst("cond_team_enter_f", 16, 8)
api.shot("cond_team")
api.wait(40)
api.shot("cond_team_settle")
api.tap("B", 4, 45)
api.shot("cond_team_back")
-- 状态 → 查找（右侧条件列表）
api.tap("DOWN", 4, 20)
api.shot("cond_on_search")
api.tap("A", 4, 90)
api.burst("cond_search_f", 16, 8)
api.shot("cond_search")
api.wait(40)
api.shot("cond_search_settle")
-- 查找 → 帅气（第一项）→ 结果列表 → 宝可梦详情
api.tap("A", 4, 90)
api.burst("search_list_f", 16, 8)
api.shot("search_list")
api.wait(40)
api.shot("search_list_settle")
api.tap("A", 4, 90)
api.burst("search_detail_f", 16, 8)
api.shot("search_detail")
api.wait(40)
api.shot("search_detail_settle")
api.tap("B", 4, 45)
api.shot("search_detail_back")
api.tap("B", 4, 45)
api.shot("search_list_back")
api.tap("B", 4, 45)
api.shot("cond_search_back")
api.tap("B", 4, 45)
api.shot("cond_back")

-- ── 3. 训练家之眼 ────────────────────────────────────────────────────────
api.tap("DOWN", 4, 20)
api.shot("nav_on_trainer")
api.tap("A", 4, 90)
api.burst("trainer_enter_f", 16, 8)
api.shot("trainer_enter")
api.wait(40)
for i = 1, 4 do
    api.tap("DOWN", 4, 20)
    api.shot(string.format("trainer_down%d", i))
end
for _ = 1, 4 do api.tap("UP", 4, 20) end
api.tap("A", 4, 90)
api.burst("trainer_detail_f", 16, 8)
api.shot("trainer_detail")
api.wait(40)
for _, k in ipairs({"L", "R"}) do
    api.tap(k, 4, 20)
    api.shot("trainer_detail_" .. k)
end
api.tap("B", 4, 45)
api.shot("trainer_detail_back")
api.tap("B", 4, 45)
api.shot("trainer_list_back")

-- ── 4. 纪念奖章 ──────────────────────────────────────────────────────────
api.tap("DOWN", 4, 20)
api.shot("nav_on_ribbon")
api.tap("A", 4, 90)
api.burst("ribbon_enter_f", 16, 8)
api.shot("ribbon_enter")
api.wait(40)
api.shot("ribbon_settle")
for i = 1, 3 do
    api.tap("DOWN", 4, 20)
    api.shot(string.format("ribbon_down%d", i))
end
api.tap("B", 4, 45)
api.shot("ribbon_back")

-- ── 5. 关闭 ──────────────────────────────────────────────────────────────
api.tap("DOWN", 4, 20)
api.shot("nav_on_off")
api.tap("A", 4, 90)
api.burst("nav_off_f", 16, 8)
api.shot("nav_off")
api.wait(30)
api.shot("nav_off_settle")

-- ── 再开一次确认可重复进入 ───────────────────────────────────────────────
L.open_menu_at(api, L.MENU.NAV)
api.tap("A", 4, 90)
api.burst("nav_reopen_f", 16, 8)
api.shot("nav_reopen")
api.wait(40)
api.shot("nav_reopen_settle")
api.tap("B", 4, 45)
api.tap("B", 4, 45)
api.shot("nav_closed")

return api.S
