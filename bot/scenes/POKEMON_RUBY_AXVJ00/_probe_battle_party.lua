-- ============================================================================
-- _probe_battle_party.lua — 战斗内换人队伍菜单（状态图标验证，2026-12-11）
--
-- 目的：进入野生战斗 → 打开「ポケモン」队伍菜单，检查 5 种状态图标
--       （麻痹/中毒/灼伤/睡眠/冰冻）在战斗队伍菜单里是否正常。
--
-- 触发：Route118 草丛 hunt（同 battle_yawn 的既有路径），右侧遇敌表 12 槽
--       同物种/等级消除选槽随机；队伍状态用 gPlayerParty+0x50 运行时写。
--
-- 存档：summary_status_icons.sav（火焰鸡队伍，Route118 68,7）
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local PARTY   = 0x03004290
local SLOT    = 0x64
local ST      = 0x50
local WILD    = 0x08378A44          -- Route118 land 12 槽 × 4B
local SPECIES = 79                  -- 呆呆兽
local LEVEL   = 50

local STATES = { 0x40, 0x08, 0x10, 0x03, 0x20 }  -- PAR/PSN/BRN/SLP/FRZ

local api = L.new()
L.preamble(api)
api.shot("bp_ov")

local writes = {}
for i, v in ipairs(STATES) do
    writes[#writes + 1] = { addr = PARTY + (i - 1) * SLOT + ST,
                            width = 4, value = v,
                            note = "slot" .. (i - 1) }
end
api.poke(writes)
api.probe({ addr = PARTY, len = 600, tag = "party_status" })

local word = (SPECIES << 16) | ((LEVEL & 0xFF) << 8) | (LEVEL & 0xFF)
local cells = {}
for i = 0, 11 do
    cells[#cells + 1] = { addr = WILD + i * 4, width = 4, value = word,
                          note = "s" .. i }
end
api.pokecart(cells)

api.hunt{ dir = "DOWN", x = 68, y = 7, steps = 40, timeout = 120 }
api.await{ any_of = { 0x0000, 0xBF40 }, timeout = 1500, tag = "battle" }
api.burst("bp_transition", 20, 8)

-- 开场台词推到主菜单
for i = 1, 3 do
    api.tap("A", 4, 40)
    api.burst("bp_intro" .. i, 10, 8)
end
api.tap("B", 4, 40)
api.shot("bp_menu")

-- 战斗主菜单：たたかう / バッグ / ポケモン / にげる → DOWN×2 + A
api.tap("DOWN", 4, 20)
api.tap("DOWN", 4, 20)
api.burst("bp_cursor", 6, 6)
api.tap("A", 4, 70)
api.burst("bp_party", 10, 6)
api.shot("bp_party")

-- 选第 2 只（确认菜单可用；不实际替换，避免改变验收画面）
api.tap("DOWN", 4, 20)
api.burst("bp_sel2", 6, 6)
api.shot("bp_sel2")
api.tap("B", 4, 50)
api.tap("B", 4, 50)
api.shot("bp_back")
return api.S
