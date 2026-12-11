-- ============================================================================
-- _probe_dex_cry_tab.lua — 摸清图鉴条目页怎么切到「叫声」页
--
-- 目的：dex 场景里「条目页 → RIGHT → A」实测进的是分布地图，不是叫声页。
--       这里逐键试探 RIGHT / LEFT / DOWN / A 的组合，用截图确认哪一步让
--       顶部页签「叫声」高亮并进入 VU 表页面（BUG-52 复现用）。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("pc_overworld")

L.open_menu_at(api, 1)
api.burst("pc_menu_f", 8, 6)
api.shot("pc_menu")

api.tap("A", 4, 100)
api.burst("pc_list_f", 16, 8)
api.shot("pc_list")

for _ = 1, 25 do api.tap("UP", 2, 10) end
api.shot("pc_top")

api.tap("A", 4, 30)
api.burst("pc_entry_f", 8, 6)
api.shot("pc_entry")

api.tap("RIGHT", 4, 20)
api.burst("pc_r1_f", 6, 4)
api.shot("pc_r1")

api.tap("RIGHT", 4, 20)
api.burst("pc_r2_f", 6, 4)
api.shot("pc_r2")

api.tap("A", 4, 50)
api.burst("pc_a1_f", 12, 6)
api.shot("pc_a1")

api.tap("B", 4, 30)
api.shot("pc_b1")

api.tap("LEFT", 4, 20)
api.burst("pc_l1_f", 6, 4)
api.shot("pc_l1")

api.tap("DOWN", 4, 20)
api.burst("pc_d1_f", 6, 4)
api.shot("pc_d1")

api.tap("A", 4, 50)
api.burst("pc_a2_f", 12, 6)
api.shot("pc_a2")

return api.S
