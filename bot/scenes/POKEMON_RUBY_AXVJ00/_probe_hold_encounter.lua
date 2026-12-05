-- ============================================================================
-- _probe_hold_encounter.lua — 复现「遇敌时方向键仍按住」的闪退
--
--   与 battle_full 相同：钉 RNG + hunt 走草丛遇敌。
--   唯一差别：hunt 在 DISPCNT 改变（遇敌）那一帧**不松手**，模拟玩家一直
--   按着方向键；随后连帧 burst 看转场是否回到标题画面。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

local ADDR_RNG = 0x03004818

L.preamble(api)
api.shot("hold_ov")

api.poke{ { addr = ADDR_RNG, width = 4, value = 0x0000AAAA, note = "钉 RNG" } }
api.hunt{ dir = "DOWN", x = 68, y = 7, steps = 40, timeout = 120,
          hold_on_hit = true }

-- 转场 + 战斗前若干秒逐帧；如果游戏软重置，这里会拍到标题画面
api.burst("hold_transition", 45, 4)
api.wait(120)
api.shot("hold_after")

return api.S