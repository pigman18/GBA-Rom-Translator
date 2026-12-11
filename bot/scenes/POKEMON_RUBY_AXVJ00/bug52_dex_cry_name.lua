-- ============================================================================
-- bug52_dex_cry_name.lua — BUG-52：图鉴详情「叫声」页宝可梦名首字乱码
--
-- 【现象】图鉴详情「叫声」页里，宝可梦名第一个字显示为乱码/残字
--   （妙蛙花 → 首个字形乱码 + 「蛙花」）。origin 同位置正常显示
--   日文名「フシギバナ」。
--
-- 【到达路径】野外 → START → ずかん → 列表顶部 → A 进条目页
--   → RIGHT ×2 → A 进「叫声」页（VU 表）
--
--   实测要点（_probe_dex_cry_tab 帧 64、本场景帧 b52_cry_003）：
--   两次 RIGHT 之间必须让画面 settle（burst + shot），连续 tap 会被吞，
--   A 就停在条目页或落进「分布」地图页。
--
-- 【覆盖】No.003 妙蛙花。
--   同现象也在 No.027 穿山鼠 / No.041 超音蝠上复现过
--   （20261211T182732_414074 帧 53/66），但那两次是同一次运行里连做，
--   按键状态难以稳定重放，故本场景只保留首只，避免把不稳定步骤写进来。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

L.preamble(api)
api.shot("b52_overworld")

L.open_menu_at(api, 1)
api.burst("b52_menu_f", 8, 6)
api.shot("b52_menu")

api.tap("A", 4, 100)
api.burst("b52_list_f", 16, 8)
api.shot("b52_list")

for _ = 1, 25 do api.tap("UP", 2, 10) end
api.shot("b52_top")

api.tap("A", 4, 30)
api.burst("b52_entry_f", 8, 6)
api.shot("b52_entry")

api.tap("RIGHT", 4, 20)
api.burst("b52_r1_f", 6, 4)
api.shot("b52_r1")

api.tap("RIGHT", 4, 20)
api.burst("b52_r2_f", 6, 4)
api.shot("b52_r2")

api.tap("A", 4, 50)
api.burst("b52_cry_f", 12, 6)
api.shot("b52_cry")

api.tap("B", 4, 30)
api.burst("b52_back_f", 6, 6)
api.shot("b52_back")

return api.S
