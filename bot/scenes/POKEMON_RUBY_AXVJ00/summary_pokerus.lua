-- ============================================================================
-- summary_pokerus.lua — 摘要页宝可病毒（Pokérus）图标
--
-- 目的：slot0 火焰鸡带 Pokérus（strain=1、剩 1 天），拍
--   ① 队伍列表（游戏对 Pokérus 不画图标，应显示等级）
--   ② 摘要信息页（状态框 + 7 帧图集第 6 帧「ウイルス / 病毒」）
--
-- 存档：summary_pokerus.sav
--   由 summary_status_icons.sav 经 scripts/saves/set_pokerus.py 派生：
--   slot0 Misc.pokerus=0x11、明文 status 清零、checkword 已重算。
--
-- 导航：火焰鸡没有场地招式，动作菜单第一项固定「查看能力」。
-- ============================================================================
local L = dofile((os.getenv("BOT_ROOT") or "."):gsub("\\", "/"):gsub("/+$", "")
                 .. "/scenes/" .. os.getenv("BOT_GAME_ID") .. "/_lib.lua")

local api = L.new()
L.preamble(api)
api.shot("pk_ov")

-- 读档时 UpdatePartyPokerusTime 会按 RTC 天数把病毒治愈（0x11 -> 0x10），
-- 摘要就只剩「已痊愈」不画图标。这里把 slot0 的密文 word 与 checkword
-- 恢复成存档值（pokerus=0x11、strain=1/剩 1 天），等价于「仍在感染期」。
-- 常量来自 summary_pokerus.sav 的 mon0：word=0x2f3e1e2d、checkword=0xd9db。
api.poke{
    { addr = 0x03004290 + 0x44, width = 4, value = 0x2f3e1e2d, note = "pokerus word" },
    { addr = 0x03004290 + 0x1C, width = 2, value = 0xD9DB,     note = "checkword" },
}

L.open_menu_at(api, L.MENU.POKEMON)
api.shot("pk_on_item")
api.tap("A", 4, 60)
api.burst("pk_party_enter", 10, 6)
api.shot("pk_party_list")

-- slot0 动作菜单 → 查看能力（无场地招式，第一项）
api.tap("A", 4, 60)
api.burst("pk_action", 6, 6)
api.shot("pk_action")
api.tap("A", 4, 140)
api.burst("pk_summary_enter", 10, 8)
api.shot("pk_summary_info")

-- 翻两页确认列表页不显示 Pokérus 图标（游戏行为）
for i = 1, 2 do
    api.tap("RIGHT", 4, 45)
    api.burst("pk_tab" .. i, 8, 6)
    api.shot("pk_tab" .. i)
end

for _ = 1, 3 do api.tap("B", 4, 60) end
api.shot("pk_closed")
return api.S
