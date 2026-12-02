-- ============================================================================
-- battle_flee.lua — 野生战斗「逃跑」全流程逐帧
--
-- 【目的】验证逃跑相关文案：
--   战斗主菜单 → 选「にげる」→ 逃跑结果消息（成功「顺利逃走了！」/失败「跑不掉！」）
--   重点抓「逃跑成功」那句的逐帧（历史反馈：截图见到疑似 `5 顺利逃走了！`
--   首字符异常，需密采确认是控制码未展开还是残留）。
--
-- 【遇敌】沿用 battle_full 的确定性遇敌：先 prove(加载.sav) → 钉 RNG → hunt
--   （先 poke 后 hunt，两侧同在第 5 格遇敌，已实测定型）。
--
-- 【主菜单布局】2×2：たたかう(0,0) バッグ(0,1)
--                    ポケモン(1,0) にげる (1,1)
--   ⇒ 到「にげる」= DOWN 再 RIGHT。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")
local api = L.new()

local ADDR_RNG = 0x03004818

L.preamble(api)
api.shot("fl_ov")

-- ── 确定性遇敌 ─────────────────────────────────────────────────────────────
api.poke{ { addr = ADDR_RNG, width = 4, value = 0x0000AAAA, note = "钉 RNG" } }
api.hunt{ dir = "DOWN", x = 68, y = 7, steps = 40, timeout = 120 }

api.await{ any_of = { 0x0000, 0xBF40 }, timeout = 900, tag = "battle" }
api.burst("fl_transition", 20, 8)

-- ── 开场台词 ───────────────────────────────────────────────────────────────
for i = 1, 3 do
    api.tap("A", 4, 40)
    api.burst(string.format("fl_intro%d", i), 10, 8)
end

-- ── 战斗主菜单 ─────────────────────────────────────────────────────────────
-- ⚠ 开场台词推完后 A 会**直接落进招式列表**（battle_switch 实测同现象），
--   先按 B 退回行动菜单，再移到「にげる」。
api.tap("B", 4, 40)              -- 退出招式列表 → 行动菜单(たたかう)
api.shot("fl_menu")
api.tap("DOWN", 4, 24)           -- 第 1 行 → 第 2 行
api.tap("RIGHT", 4, 24)          -- 左列 → 右列 = にげる
api.burst("fl_on_flee", 6, 6)
api.shot("fl_on_flee_settled")

-- ── 确认逃跑 ───────────────────────────────────────────────────────────────
api.tap("A", 4, 60)
-- 逃跑结果消息：密采（每 4 帧一张，覆盖逐字打印）
api.burst("fl_flee_msg", 40, 4)
api.shot("fl_flee_settled")
-- 逃跑成功 → 回野外；失败 → 回战斗。两种都多采一段
api.burst("fl_after", 24, 6)
api.shot("fl_end")

return api.S
