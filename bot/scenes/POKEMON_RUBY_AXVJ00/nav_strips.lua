-- ============================================================================
-- nav_strips.lua — ポケナビ主菜单条带专用采集（0x083B9434 OBJ tileset）
--
-- 【到达目标】野外 → START → 「ポケナビ」→ A → 主菜单
--   → 5 项逐项下移（每项条带的选中/高亮状态）
--   → 进入第 1 项（ホウエンマップ）截子界面 → B
--   → 进入第 4 项（きあいパンチ）确认实际功能画面 → B
--   → 第 5 项（スイッチオフ）截关闭动作
--
-- 【为什么单独建场景】
--   0x083B9434 是 OBJ 4bpp LZ77 tileset（5 条 128×16 条带），OAM 直接引用
--   tile 0x88 起；navigator.lua 有 200 帧、主菜单只占几帧，验收时要反复跑。
--   这里只走主菜单条带，帧少、可重复，专门对比 5 条文字与高亮态。
--
-- 【观察点】每帧保留 VRAM/OAM dump：
--   - 5 条文字是否完整、居左、与图标方块/条带底色对齐；
--   - 选中项高亮时条带与文字是否都正常；
--   - 第 4 项实际功能画面（用于确定译名，CN 版此处写「纪念奖章」）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("overworld")

-- ── 进 ポケナビ（系统菜单第 4 项）──────────────────────────────────────────
L.open_menu_at(api, L.MENU.NAV)
api.shot("nav_on_item")
api.tap("A", 4, 90)
api.burst("nav_boot_f", 20, 8)
api.shot("nav_boot")
api.wait(60)
api.shot("nav_home")            -- 5 条全可见、第 1 项选中

-- ── 5 项逐项下移：主菜单条带的高亮/选中态 ──────────────────────────────────
for i = 2, 5 do
    api.tap("DOWN", 4, 30)
    api.burst(string.format("nav_item%d_f", i), 6, 6)
    api.shot(string.format("nav_item%d", i))
end
for _ = 1, 4 do api.tap("UP", 4, 10) end
api.wait(20)
api.shot("nav_back_top")

-- ── 第 1 项：ホウエンマップ 子界面 ────────────────────────────────────────
api.tap("A", 4, 90)
api.burst("nav_map_f", 16, 8)
api.shot("nav_map")
api.wait(40)
api.shot("nav_map_settle")
api.tap("B", 4, 45)
api.burst("nav_map_back_f", 10, 6)
api.shot("nav_map_back")

-- ── 第 4 项：きあいパンチ（确认实际功能，决定译名）──────────────────────────
for _ = 1, 3 do api.tap("DOWN", 4, 20) end
api.shot("nav_punch_sel")
api.tap("A", 4, 90)
api.burst("nav_punch_f", 16, 8)
api.shot("nav_punch")
api.wait(40)
api.shot("nav_punch_settle")
api.tap("B", 4, 45)
api.burst("nav_punch_back_f", 10, 6)
api.shot("nav_punch_back")

-- ── 第 5 项：スイッチオフ（关闭导航）────────────────────────────────────
api.tap("DOWN", 4, 20)
api.shot("nav_off_sel")
api.tap("A", 4, 90)
api.burst("nav_off_f", 16, 8)
api.shot("nav_off")
api.wait(30)
api.shot("nav_off_settle")

return api.S
