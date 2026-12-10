-- ============================================================================
-- summary_status_icons.lua — 队伍/摘要页状态图标（多状态）
--
-- 目的：把队伍 5 只分别设成 麻痹/中毒/灼伤/睡眠/冰冻，拍
--   ① 队伍列表：5 只同时显示各自状态图标（等级位置被图标替换）
--   ② 摘要信息页：slot0 轮换 5 个状态值，逐状态各一张
--
-- 状态写哪里：实时队伍 gPlayerParty = 0x03004290（日版实测），
--   每只 0x64 字节，status 是明文 u32 在 +0x50。
--   写入用 api.poke（prove 之后），写后自动读回复核。
--
-- 状态值（pokeruby include/constants/battle.h）：
--   PSN 0x08 / PAR 0x40 / BRN 0x10 / SLP 0x01..0x07 / FRZ 0x20 / TOX 0x80
--   TOX 与原版 PSN 共用图标，不单独占槽。
--
-- 导航：动作菜单会记住上次选项，摘要 B 返回后再按 A 的时机不稳；
--   每次退出队伍菜单重进，按键序列与首次一致（A→A），稳定。
--
-- 存档：summary_status_icons.sav（复制自 summary_type_icons.sav，火焰鸡队伍）
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local PARTY = 0x03004290
local SLOT  = 0x64
local ST    = 0x50

local STATES = {
    { key = "par", value = 0x40 },
    { key = "psn", value = 0x08 },
    { key = "brn", value = 0x10 },
    { key = "slp", value = 0x03 },
    { key = "frz", value = 0x20 },
}

local function exit_all(api)
    for _ = 1, 3 do api.tap("B", 4, 60) end
    api.wait(30)
end

local api = L.new()
L.preamble(api)
api.shot("overworld")

-- ① 五只各一种状态，先拍队伍列表
local writes = {}
for i, s in ipairs(STATES) do
    writes[#writes + 1] = {
        addr = PARTY + (i - 1) * SLOT + ST,
        width = 4, value = s.value,
        note = "slot" .. (i - 1) .. " " .. s.key,
    }
end
api.poke(writes)
api.probe({ addr = PARTY, len = 600, tag = "party_after_status" })

L.open_menu_at(api, L.MENU.POKEMON)
api.shot("si_on_item")
api.tap("A", 4, 60)
api.shot("si_enter")
api.burst("si_party_enter", 10, 6)
api.shot("si_party_list")
exit_all(api)

-- ② 摘要页：slot0 轮换 5 个状态值，每次从系统菜单重进
for i, s in ipairs(STATES) do
    if i > 1 then
        api.poke({ { addr = PARTY + ST, width = 4, value = s.value,
                     note = "slot0 " .. s.key } })
    end
    -- 系统菜单会记住上次光标（ポケモン），不能再走 open_menu_at 的
    -- UP×8（8 项菜单会绕回原位，再 DOWN 就跑到 バッグ）。
    api.tap("START", 4, 60)
    api.wait(30)
    api.tap("A", 4, 60)
    api.burst("si_reenter_" .. s.key, 6, 6)
    api.tap("A", 4, 60)          -- slot0 动作菜单（第一项 = 查看能力）
    api.tap("A", 4, 140)         -- 进摘要
    api.burst("si_summary_" .. s.key, 10, 8)
    api.shot("si_summary_" .. s.key)
    exit_all(api)
end

L.exit_to_overworld(api, 2, "si_closed")
return api.S
