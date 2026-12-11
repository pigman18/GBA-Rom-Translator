-- 临时探针：健康宝可梦（slot1 巨沼怪）摘要页不应出现「状态」标签（BUG-45 回归）
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()
L.preamble(api)
L.open_menu_at(api, L.MENU.POKEMON)
api.tap("A", 4, 60)
api.tap("DOWN", 4, 30)      -- slot1 巨沼怪
api.tap("A", 4, 60)         -- 动作菜单：冲浪/查看能力/...
api.tap("DOWN", 4, 20)      -- 查看能力
api.tap("A", 4, 160)
api.burst("hs_info", 8, 8)
api.shot("hs_info")
for _ = 1, 3 do api.tap("B", 4, 60) end
return api.S
